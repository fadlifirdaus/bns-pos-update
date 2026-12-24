#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EXE_DIR="$REPO_ROOT/exe"
ZIP_DIR="$REPO_ROOT/zip"
ENV_PATH="$REPO_ROOT/.env"
JSON_PATH="$REPO_ROOT/version.json"
TEMP_ROOT="$(mktemp -d /tmp/bns_pos_hash_XXXXXX)"

cleanup() {
    rm -rf "$TEMP_ROOT"
}
trap cleanup EXIT

for cmd in 7z sha256sum jq; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "[ERROR] Tool '$cmd' tidak ditemukan. Install: sudo apt install p7zip-full jq" >&2
        exit 1
    fi
done

if [[ ! -f "$ENV_PATH" ]]; then
    echo "[ERROR] File '.env' tidak ditemukan di: $ENV_PATH" >&2
    exit 1
fi

# Baca ARCHIVE_PASSWORD dari .env
ARCHIVE_PASSWORD="$(grep -E '^ARCHIVE_PASSWORD=' "$ENV_PATH" | head -n 1 | cut -d '=' -f2- | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e 's/^["'\'']//' -e 's/["'\'']$//')"
if [[ -z "$ARCHIVE_PASSWORD" ]]; then
    echo "[ERROR] ARCHIVE_PASSWORD kosong atau tidak ditemukan di dalam .env" >&2
    exit 1
fi

[[ ! -d "$EXE_DIR" ]] && { echo "[ERROR] Folder 'exe' tidak ditemukan: $EXE_DIR" >&2; exit 1; }
[[ ! -f "$JSON_PATH" ]] && { echo "[ERROR] File 'version.json' tidak ditemukan: $JSON_PATH" >&2; exit 1; }

mkdir -p "$ZIP_DIR"

get_extracted_exe_hash() {
    local installer_path="$1"
    local target_exe_name="$2"
    local subfolder="$3"

    local extract_dir="$TEMP_ROOT/$subfolder"
    mkdir -p "$extract_dir"

    echo "[EXTRACT] $(basename "$installer_path")..." >&2
    7z x "$installer_path" "-o$extract_dir" -y >/dev/null

    local target_file
    target_file="$(find "$extract_dir" -type f -iname "$target_exe_name" | head -n 1)"
    if [[ -z "$target_file" ]]; then
        echo "[ERROR] File '$target_exe_name' tidak ditemukan di dalam $(basename "$installer_path")" >&2
        exit 1
    fi

    local hash
    hash="$(sha256sum "$target_file" | awk '{print toupper($1)}')"
    echo "  -> $target_exe_name : $hash" >&2
    echo "$hash"
}

create_encrypted_zip() {
    local installer_path="$1"
    local base_name safe_name zip_path

    base_name="$(basename "$installer_path")"
    base_name="${base_name%.*}"
    safe_name="$(echo "$base_name" | tr -s ' ' '.').zip"
    zip_path="$ZIP_DIR/$safe_name"

    rm -f "$zip_path"
    echo "[ZIP] Membuat $safe_name (AES-256)..." >&2
    7z a -tzip -mem=AES256 "-p$ARCHIVE_PASSWORD" "$zip_path" "$installer_path" >/dev/null
    echo "  -> Tersimpan di: zip/$safe_name" >&2
}

shopt -s nullglob nocaseglob
installers=("$EXE_DIR"/*.exe)
shopt -u nullglob nocaseglob

if [[ ${#installers[@]} -eq 0 ]]; then
    echo "[WARN] Tidak ada file .exe di dalam folder '$EXE_DIR'."
    exit 0
fi

updated=false

for file in "${installers[@]}"; do
    name="$(basename "$file")"
    name_lower="${name,,}"

    is_admin=false; is_32=false; is_64=false
    [[ "$name_lower" == *"admin"* ]] && is_admin=true
    [[ "$name_lower" == *"32bit"* ]] && is_32=true
    [[ "$name_lower" == *"64bit"* ]] && is_64=true

    if [[ "$is_32" == false && "$is_64" == false ]]; then
        echo "[SKIP] Tidak bisa mendeteksi 32Bit/64Bit dari nama file: $name"
        continue
    fi

    if [[ "$is_admin" == true ]]; then
        if [[ "$is_32" == true ]]; then
            hash="$(get_extracted_exe_hash "$file" "BNSUDAYAPOSAdmin.exe" "admin_32")"
            jq --arg h "$hash" '.admin.sha256_32 = $h' "$JSON_PATH" > "$JSON_PATH.tmp" && mv "$JSON_PATH.tmp" "$JSON_PATH"
        else
            hash="$(get_extracted_exe_hash "$file" "BNSUDAYAPOSAdmin.exe" "admin_64")"
            jq --arg h "$hash" '.admin.sha256_64 = $h' "$JSON_PATH" > "$JSON_PATH.tmp" && mv "$JSON_PATH.tmp" "$JSON_PATH"
        fi
    else
        if [[ "$is_32" == true ]]; then
            hash="$(get_extracted_exe_hash "$file" "BNSUDAYA.exe" "pos_32")"
            jq --arg h "$hash" '.pos.sha256_32 = $h' "$JSON_PATH" > "$JSON_PATH.tmp" && mv "$JSON_PATH.tmp" "$JSON_PATH"
        else
            hash="$(get_extracted_exe_hash "$file" "BNSUDAYA.exe" "pos_64")"
            jq --arg h "$hash" '.pos.sha256_64 = $h' "$JSON_PATH" > "$JSON_PATH.tmp" && mv "$JSON_PATH.tmp" "$JSON_PATH"
        fi
    fi

    create_encrypted_zip "$file"
    updated=true
done

if [[ "$updated" == true ]]; then
    echo ""
    echo "[SUKSES] version.json diperbarui & semua ZIP ber-password siap di folder 'zip/'!"
fi