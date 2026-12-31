#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ZIP_DIR="$REPO_ROOT/zip"
JSON_PATH="$REPO_ROOT/version.json"
TARGET_ARG="${1:-}"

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

format_group_summary() {
    local files=("$@")
    local count="${#files[@]}"
    if [[ "$count" -eq 0 ]]; then
        echo "0 file"
        return
    fi
    local total_bytes=0
    local f sz
    for f in "${files[@]}"; do
        sz="$(wc -c < "$f")"
        total_bytes=$((total_bytes + sz))
    done
    local mb
    mb="$(awk -v b="$total_bytes" 'BEGIN { printf "%.2f", b / 1048576 }')"
    echo "${count} file, ${mb} MB"
}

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

do_pos=false
do_admin=false
do_tools=false
do_xampp=false

parse_selection() {
    local raw="$1"
    local cleaned="${raw//[[:space:]]/}"
    if [[ -z "$cleaned" || "$cleaned" == "0" ]]; then
        echo "[INFO] Upload dibatalkan."
        exit 0
    fi

    IFS=',' read -r -a tokens <<< "$cleaned"
    local tok lower
    for tok in "${tokens[@]}"; do
        lower="${tok,,}"
        case "$lower" in
            1|pos)
                do_pos=true
                ;;
            2|admin)
                do_admin=true
                ;;
            3|tools)
                do_tools=true
                ;;
            4|xampp)
                do_xampp=true
                ;;
            a|all)
                do_pos=true
                do_admin=true
                do_tools=true
                do_xampp=true
                ;;
            *)
                echo "[ERROR] Pilihan tidak valid: '$tok'. Gunakan 1/pos, 2/admin, 3/tools, 4/xampp, A/all, atau 0 untuk batal." >&2
                exit 1
                ;;
        esac
    done
}

if [[ -z "$TARGET_ARG" ]]; then
    echo "========================================"
    echo "   PILIH TARGET RELEASE (zip/)          "
    echo "========================================"
    printf "  [1] POS       (%-14s) : %s\n" "$POS_TAG"   "$(format_group_summary "${pos_zips[@]}")"
    printf "  [2] POS Admin (%-14s) : %s\n" "$ADMIN_TAG" "$(format_group_summary "${admin_zips[@]}")"
    printf "  [3] Tools     (%-14s) : %s\n" "$TOOLS_TAG" "$(format_group_summary "${tools_zips[@]}")"
    printf "  [4] XAMPP     (%-14s) : %s\n" "$XAMPP_TAG" "$(format_group_summary "${xampp_zips[@]}")"
    echo "  [A] Semua kategori"
    echo "  [0] Batal"
    echo "----------------------------------------"
    if [[ ${#xampp_zips[@]} -gt 0 ]]; then
        echo "[PERINGATAN] Folder zip/ berisi installer XAMPP berukuran besar."
        echo "             Pilih kategori spesifik (mis. 3 untuk Tools saja) agar tidak upload ulang file yang tidak berubah."
        echo ""
    fi
    read -r -p "Pilih target release (pisah koma mis. 1,3 | A = Semua | 0 = Batal): " choice
    parse_selection "$choice"
else
    parse_selection "$TARGET_ARG"
fi

if [[ "$do_pos" == true ]]; then
    upload_to_release "$POS_TAG"   "BNS UDAYA POS $POS_TAG"         "${pos_zips[@]}"
fi
if [[ "$do_admin" == true ]]; then
    upload_to_release "$ADMIN_TAG" "BNS UDAYA POS Admin $ADMIN_TAG" "${admin_zips[@]}"
fi
if [[ "$do_tools" == true ]]; then
    upload_to_release "$TOOLS_TAG" "BNS UDAYA Tools $TOOLS_TAG"     "${tools_zips[@]}"
fi
if [[ "$do_xampp" == true ]]; then
    upload_to_release "$XAMPP_TAG" "XAMPP Installer $XAMPP_TAG"     "${xampp_zips[@]}"
fi
