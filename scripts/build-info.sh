#!/usr/bin/env bash
#
# Cetak info build (KEY=VALUE, satu per baris) dari source Mesa yang sudah di-checkout.
#
# Pakai:  bash build-info.sh <mesa_dir>
#
# Dipakai oleh job Android dan glibc, sehingga keduanya selalu menghasilkan
# RELEASE_TITLE yang sama dari commit Mesa yang sama.

set -euo pipefail

mesa_dir="${1:?pakai: $0 <mesa_dir>}"

cd "$mesa_dir"

mesa_ver="$(tr -d '[:space:]' < VERSION)"
clean_ver="${mesa_ver%%-*}"

header="include/vulkan/vulkan_core.h"
vk_patch="$(sed -n 's/^#define VK_HEADER_VERSION \([0-9]\+\).*/\1/p' "$header" | head -n1)"
vk_mm="$(sed -n 's/^#define VK_HEADER_VERSION_COMPLETE VK_MAKE_API_VERSION(0, \([0-9]\+\), \([0-9]\+\),.*/\1.\2/p' "$header" | head -n1)"
vk_mm="${vk_mm:-1.4}"
if [ -n "$vk_patch" ]; then
	vulkan_ver="${vk_mm}.${vk_patch}"
else
	vulkan_ver="$vk_mm"
fi

echo "MESA_VER=$mesa_ver"
echo "CLEAN_VER=$clean_ver"
# turnip-v<versi lengkap>[-<tag source version>]-<commit 7 karakter>
# Mengikuti VERSION Mesa: 27.0.0-devel -> turnip-v27.0.0-devel-25b1b40,
# sedangkan 26.1.2 (tanpa tag) -> turnip-v26.1.2-25b1b40.
ver_tag=""
case "$mesa_ver" in *-*) ver_tag="-${mesa_ver#*-}" ;; esac
echo "RELEASE_TITLE=turnip-v${clean_ver}${ver_tag}-$(git rev-parse --short=7 HEAD)"
echo "MESA_COMMIT=$(git rev-parse HEAD)"
echo "COMMIT_HASH=$(git rev-parse --short=12 HEAD)"
echo "COMMIT_DATE=$(git show -s --format=%cs HEAD)"
echo "BUILD_DATE=$(date -u +%Y-%m-%d)"
echo "VULKAN_VER=$vulkan_ver"
