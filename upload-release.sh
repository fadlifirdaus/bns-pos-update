#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ZIP_DIR="$REPO_ROOT/zip"
JSON_PATH="$REPO_ROOT/version.json"

for cmd in gh jq; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        echo "[ERROR] '$cmd' tidak ditemukan." >&2
        exit 1
    fi
done

POS_TAG="v$(jq -r '.pos.version' "$JSON_PATH")"
ADMIN_TAG="admin-v$(jq -r '.admin.version' "$JSON_PATH")"
TOOLS_TAG="tools-v$(jq -r '.tools.updater.version // "1.1.0"' "$JSON_PATH")"
XAMPP_TAG="xampp-v$(jq -r '.xampp.version // "8.6.1"' "$JSON_PATH")"

upload_to_release() {
    local tag="$1"
    local title="$2"
    shift 2
    local files=("$@")

    if [[ ${#files[@]} -eq 0 ]]; then
        echo "[SKIP] Tidak ada file ZIP untuk $tag"
        return
    fi

    if gh release view "$tag" >/dev/null 2>&1; then
        echo "[UPLOAD] Release $tag sudah ada, meng-upload/menimpa aset..."
        gh release upload "$tag" "${files[@]}" --clobber
    else
        echo "[CREATE] Membuat release baru $tag & meng-upload aset..."
        gh release create "$tag" "${files[@]}" --title "$title" --notes "Auto release $title"
    fi
    echo "[OK] Berhasil upload ke $tag!"
}

shopt -s nullglob
pos_zips=()
admin_zips=()
tools_zips=()
xampp_zips=()
for f in "$ZIP_DIR"/*.zip; do
    base="$(basename "$f")"
    lower="${base,,}"
    if [[ "$lower" == "pos-updater.zip" || "$lower" == "udaya-setup.zip" || "$lower" == "udaya-import.zip" ]]; then
        tools_zips+=("$f")
    elif [[ "$lower" == *"xampp"* ]]; then
        xampp_zips+=("$f")
    elif [[ "$lower" == *"admin"* ]]; then
        admin_zips+=("$f")
    else
        pos_zips+=("$f")
    fi
done
shopt -u nullglob

upload_to_release "$POS_TAG"   "BNS UDAYA POS $POS_TAG"         "${pos_zips[@]}"
upload_to_release "$ADMIN_TAG" "BNS UDAYA POS Admin $ADMIN_TAG" "${admin_zips[@]}"
upload_to_release "$TOOLS_TAG" "BNS UDAYA Tools $TOOLS_TAG"     "${tools_zips[@]}"
upload_to_release "$XAMPP_TAG" "XAMPP Installer $XAMPP_TAG"     "${xampp_zips[@]}"
