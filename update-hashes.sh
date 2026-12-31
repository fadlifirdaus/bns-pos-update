#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
EXE_DIR="$REPO_ROOT/exe"
TOOLS_DIR="$REPO_ROOT/tools"
XAMPP_DIR="$REPO_ROOT/xampp"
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

ARCHIVE_PASSWORD="$(grep -E '^ARCHIVE_PASSWORD=' "$ENV_PATH" | head -n 1 | cut -d '=' -f2- | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e 's/^["'\'']//' -e 's/["'\'']$//')"
if [[ -z "$ARCHIVE_PASSWORD" ]]; then
    echo "[ERROR] ARCHIVE_PASSWORD kosong atau tidak ditemukan di dalam .env" >&2
    exit 1
fi

[[ ! -f "$JSON_PATH" ]] && { echo "[ERROR] File 'version.json' tidak ditemukan: $JSON_PATH" >&2; exit 1; }
mkdir -p "$ZIP_DIR"

get_direct_exe_hash() {
    local exe_path="$1"
    local hash
    hash="$(sha256sum "$exe_path" | awk '{print toupper($1)}')"
    echo "  -> $(basename "$exe_path") : $hash" >&2
    echo "$hash"
}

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
    echo "$safe_name"
}

updated=false

process_tool_file() {
    local file="$1"
    local name name_lower tools_ver hash zip_name url
    name="$(basename "$file")"
    name_lower="${name,,}"
    tools_ver="$(jq -r '.tools.updater.version // "1.1.0"' "$JSON_PATH")"
    hash="$(get_direct_exe_hash "$file")"
    zip_name="$(create_encrypted_zip "$file")"
    url="https://github.com/fadlifirdaus/bns-pos-update/releases/download/tools-v${tools_ver}/${zip_name}"

    case "$name_lower" in
        pos-updater.exe)
            jq --arg h "$hash" --arg u "$url" '.tools.updater.sha256 = $h | .tools.updater.url = $u' "$JSON_PATH" > "$JSON_PATH.tmp" && mv "$JSON_PATH.tmp" "$JSON_PATH"
            updated=true
            ;;
        udaya-setup.exe)
            jq --arg h "$hash" --arg u "$url" '.tools.setup.sha256 = $h | .tools.setup.url = $u' "$JSON_PATH" > "$JSON_PATH.tmp" && mv "$JSON_PATH.tmp" "$JSON_PATH"
            updated=true
            ;;
        udaya-import.exe)
            jq --arg h "$hash" --arg u "$url" '.tools.import.sha256 = $h | .tools.import.url = $u' "$JSON_PATH" > "$JSON_PATH.tmp" && mv "$JSON_PATH.tmp" "$JSON_PATH"
            updated=true
            ;;
        *)
            echo "[SKIP] Tool tidak dikenal: $name"
            ;;
    esac
}

process_xampp_file() {
    local file="$1"
    local name name_lower xampp_ver is_64 is_32 hash zip_name url
    name="$(basename "$file")"
    name_lower="${name,,}"
    is_64=false; is_32=false
    [[ "$name_lower" == *"x64"* || "$name_lower" == *"64bit"* || "$name_lower" == *"-64-"* ]] && is_64=true
    [[ "$name_lower" == *"x86"* || "$name_lower" == *"32bit"* || "$name_lower" == *"-32-"* ]] && is_32=true

    if [[ "$is_64" == false && "$is_32" == false ]]; then
        echo "[SKIP] Tidak bisa mendeteksi arsitektur (x64/x86) XAMPP dari nama file: $name"
        return
    fi

    xampp_ver="$(jq -r '.xampp.version // "8.6.1"' "$JSON_PATH")"
    hash="$(get_direct_exe_hash "$file")"
    zip_name="$(create_encrypted_zip "$file")"
    url="https://github.com/fadlifirdaus/bns-pos-update/releases/download/xampp-v${xampp_ver}/${zip_name}"

    if [[ "$is_64" == true ]]; then
        jq --arg h "$hash" --arg u "$url" '.xampp.sha256_64 = $h | .xampp.url_64 = $u' "$JSON_PATH" > "$JSON_PATH.tmp" && mv "$JSON_PATH.tmp" "$JSON_PATH"
    else
        jq --arg h "$hash" --arg u "$url" '.xampp.sha256_32 = $h | .xampp.url_32 = $u' "$JSON_PATH" > "$JSON_PATH.tmp" && mv "$JSON_PATH.tmp" "$JSON_PATH"
    fi
    updated=true
}

# 1. Folder exe/ (POS, Admin, atau sekaligus tools & XAMPP)
if [[ -d "$EXE_DIR" ]]; then
    shopt -s nullglob nocaseglob
    installers=("$EXE_DIR"/*.exe)
    shopt -u nullglob nocaseglob

    for file in "${installers[@]}"; do
        name="$(basename "$file")"
        name_lower="${name,,}"

        if [[ "$name_lower" == "pos-updater.exe" || "$name_lower" == "udaya-setup.exe" || "$name_lower" == "udaya-import.exe" ]]; then
            process_tool_file "$file"
            continue
        fi
        if [[ "$name_lower" == *"xampp"* ]]; then
            process_xampp_file "$file"
            continue
        fi

        is_admin=false; is_32=false; is_64=false
        [[ "$name_lower" == *"admin"* ]] && is_admin=true
        [[ "$name_lower" == *"32bit"* ]] && is_32=true
        [[ "$name_lower" == *"64bit"* ]] && is_64=true

        if [[ "$is_32" == false && "$is_64" == false ]]; then
            echo "[SKIP] Tidak bisa mendeteksi 32Bit/64Bit dari nama file: $name"
            continue
        fi

        zip_name="$(create_encrypted_zip "$file")"
        if [[ "$is_admin" == true ]]; then
            admin_ver="$(jq -r '.admin.version' "$JSON_PATH")"
            url="https://github.com/fadlifirdaus/bns-pos-update/releases/download/admin-v${admin_ver}/${zip_name}"
            if [[ "$is_32" == true ]]; then
                hash="$(get_extracted_exe_hash "$file" "BNSUDAYAPOSAdmin.exe" "admin_32")"
                jq --arg h "$hash" --arg u "$url" '.admin.sha256_32 = $h | .admin.url_32 = $u' "$JSON_PATH" > "$JSON_PATH.tmp" && mv "$JSON_PATH.tmp" "$JSON_PATH"
            else
                hash="$(get_extracted_exe_hash "$file" "BNSUDAYAPOSAdmin.exe" "admin_64")"
                jq --arg h "$hash" --arg u "$url" '.admin.sha256_64 = $h | .admin.url_64 = $u' "$JSON_PATH" > "$JSON_PATH.tmp" && mv "$JSON_PATH.tmp" "$JSON_PATH"
            fi
        else
            pos_ver="$(jq -r '.pos.version' "$JSON_PATH")"
            url="https://github.com/fadlifirdaus/bns-pos-update/releases/download/v${pos_ver}/${zip_name}"
            if [[ "$is_32" == true ]]; then
                hash="$(get_extracted_exe_hash "$file" "BNSUDAYA.exe" "pos_32")"
                jq --arg h "$hash" --arg u "$url" '.pos.sha256_32 = $h | .pos.url_32 = $u' "$JSON_PATH" > "$JSON_PATH.tmp" && mv "$JSON_PATH.tmp" "$JSON_PATH"
            else
                hash="$(get_extracted_exe_hash "$file" "BNSUDAYA.exe" "pos_64")"
                jq --arg h "$hash" --arg u "$url" '.pos.sha256_64 = $h | .pos.url_64 = $u' "$JSON_PATH" > "$JSON_PATH.tmp" && mv "$JSON_PATH.tmp" "$JSON_PATH"
            fi
        fi

        updated=true
    done
fi

# 2. Tools: pos-updater.exe, udaya-setup.exe, udaya-import.exe (folder tools/)
if [[ -d "$TOOLS_DIR" ]]; then
    shopt -s nullglob nocaseglob
    tool_files=("$TOOLS_DIR"/*.exe)
    shopt -u nullglob nocaseglob

    for file in "${tool_files[@]}"; do
        process_tool_file "$file"
    done
fi

# 3. XAMPP installer (folder xampp/)
if [[ -d "$XAMPP_DIR" ]]; then
    shopt -s nullglob nocaseglob
    xampp_files=("$XAMPP_DIR"/*.exe)
    shopt -u nullglob nocaseglob

    for file in "${xampp_files[@]}"; do
        process_xampp_file "$file"
    done
fi

if [[ "$updated" == true ]]; then
    echo ""
    echo "[SUKSES] version.json diperbarui & semua ZIP ber-password siap di folder 'zip/'!"
else
    echo "[WARN] Tidak ada file .exe yang diproses di folder exe/, tools/, atau xampp/."
fi
