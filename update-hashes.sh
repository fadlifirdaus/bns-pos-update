#!/usr/bin/env bash
set -euo pipefail

# Konfigurasi path
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EXE_DIR="$REPO_ROOT/exe"
JSON_PATH="$REPO_ROOT/version.json"
TEMP_ROOT="$(mktemp -d /tmp/bns_pos_hash_XXXXXX)"

# Pastikan folder sementara selalu dihapus saat script selesai/error
cleanup() {
    rm -rf "$TEMP_ROOT"
}
trap cleanup EXIT

# Cek dependency yang dibutuhkan
for cmd in 7z sha256sum jq; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "[ERROR] Tool '$cmd' tidak ditemukan. Install terlebih dahulu." >&2
        echo "        Debian/Ubuntu/Mint: sudo apt install p7zip-full jq" >&2
        exit 1
    fi
done

if [[ ! -d "$EXE_DIR" ]]; then
    echo "[ERROR] Folder 'exe' tidak ditemukan di: $EXE_DIR" >&2
    exit 1
fi

if [[ ! -f "$JSON_PATH" ]]; then
    echo "[ERROR] File 'version.json' tidak ditemukan di: $JSON_PATH" >&2
    exit 1
fi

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

    is_admin=false
    is_32=false
    is_64=false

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
        updated=true
    else
        if [[ "$is_32" == true ]]; then
            hash="$(get_extracted_exe_hash "$file" "BNSUDAYA.exe" "pos_32")"
            jq --arg h "$hash" '.pos.sha256_32 = $h' "$JSON_PATH" > "$JSON_PATH.tmp" && mv "$JSON_PATH.tmp" "$JSON_PATH"
        else
            hash="$(get_extracted_exe_hash "$file" "BNSUDAYA.exe" "pos_64")"
            jq --arg h "$hash" '.pos.sha256_64 = $h' "$JSON_PATH" > "$JSON_PATH.tmp" && mv "$JSON_PATH.tmp" "$JSON_PATH"
        fi
        updated=true
    fi
done

if [[ "$updated" == true ]]; then
    echo ""
    echo "[SUKSES] version.json berhasil diperbarui!"
else
    echo ""
    echo "[INFO] Tidak ada perubahan pada version.json."
fi