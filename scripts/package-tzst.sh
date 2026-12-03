#!/usr/bin/env bash
#
# Kemas libvulkan_freedreno.so hasil build GLIBC menjadi .tzst untuk Winlator.
#
# Pakai:
#   VULKAN_VER=1.4.xxx bash package-tzst.sh <libvulkan_freedreno.so> <output.tzst> <info.env>
#
# Isi paket (diekstrak Winlator ke rootfs):
#   usr/lib/libvulkan_freedreno.so
#   usr/lib/<lib tambahan>                      (mis. libxcb-xfixes.so.0, hanya jika dipakai driver)
#   usr/share/vulkan/icd.d/freedreno_icd.aarch64.json
#
# Env opsional:
#   GLIBC_ICD_LIBRARY_PATH  library_path di file ICD
#                           (default: /data/data/com.winlator/files/rootfs/lib/libvulkan_freedreno.so)
#   GLIBC_EXTRA_LIBS        lib host yang disertakan jika driver menautnya (default: libxcb-xfixes.so.0)
#   GLIBC_ROOTFS_LIBS       lib yang sudah disediakan rootfs Winlator; build gagal kalau driver
#                           butuh lib di luar daftar ini dan GLIBC_EXTRA_LIBS

set -euo pipefail

lib="$(realpath "${1:?pakai: $0 <libvulkan_freedreno.so> <output.tzst> <info.env>}")"
out="$(realpath -m "${2:?output .tzst belum diisi}")"
info="$(realpath -m "${3:?path info.env belum diisi}")"
vulkan_ver="${VULKAN_VER:?VULKAN_VER belum diisi}"

icd_path="${GLIBC_ICD_LIBRARY_PATH:-/data/data/com.winlator/files/rootfs/lib/libvulkan_freedreno.so}"
extra_libs="${GLIBC_EXTRA_LIBS-libxcb-xfixes.so.0}"
# NEEDED dari paket Turnip resmi Winlator (24.1.0, 25.0.0, 26.0.3).
rootfs_libs="${GLIBC_ROOTFS_LIBS-libz.so.1 libdrm.so.2 libxcb.so.1 libX11-xcb.so.1 libxcb-dri3.so.0 libxcb-present.so.0 libxcb-randr.so.0 libxcb-shm.so.0 libstdc++.so.6 libm.so.6 libgcc_s.so.1 libc.so.6 ld-linux-aarch64.so.1}"

die() { echo "::error::$*" >&2; exit 1; }

[ -f "$lib" ] || die "$lib tidak ditemukan"

# --- Pengaman: harus aarch64 + glibc, BUKAN hasil build Android (bionic) --------
readelf -h "$lib" | grep -q 'Machine:.*AArch64' || die "$lib bukan ELF aarch64"

needed="$(readelf -d "$lib" | sed -n 's/.*Shared library: \[\(.*\)\]/\1/p' | tr '\n' ' ')"
case " $needed " in
*" liblog.so "*|*" libandroid.so "*|*" libc.so "*|*" libdl.so "*)
	die "$lib ditaut ke libc/liblog Android (bionic). Ini build Android, bukan glibc; Winlator tidak bisa memuatnya." ;;
esac
case " $needed " in
*" libc.so.6 "*) ;;
*) die "$lib tidak ditaut ke libc.so.6 (glibc). NEEDED: $needed" ;;
esac

pkg="$(mktemp -d)"
trap 'rm -rf "$pkg"' EXIT
mkdir -p "$pkg/usr/lib" "$pkg/usr/share/vulkan/icd.d"
cp "$lib" "$pkg/usr/lib/libvulkan_freedreno.so"

cat > "$pkg/usr/share/vulkan/icd.d/freedreno_icd.aarch64.json" <<EOF
{
    "ICD": {
        "api_version": "$vulkan_ver",
        "library_arch": "64",
        "library_path": "$icd_path"
    },
    "file_format_version": "1.0.1"
}
EOF

# --- Sertakan lib tambahan hanya jika driver benar-benar menautnya --------------
bundled=""
ldcache="$(ldconfig -p 2>/dev/null || /sbin/ldconfig -p)"
for extra in $extra_libs; do
	case " $needed " in
	*" $extra "*) ;;
	*) continue ;;
	esac
	path="$(awk -v n="$extra" '$1 == n && /AArch64|aarch64/ && !found {print $NF; found=1}' <<< "$ldcache")"
	[ -n "$path" ] || die "lib tambahan $extra tidak ditemukan di host build"
	cp -L "$path" "$pkg/usr/lib/$extra"
	bundled="$bundled $extra"
done

# --- Semua dependensi harus ada di rootfs Winlator atau ikut di paket ----------
missing=""
for dep in $needed; do
	case " $rootfs_libs $bundled " in
	*" $dep "*) ;;
	*) missing="$missing $dep" ;;
	esac
done
[ -z "$missing" ] || die "driver butuh$missing, yang tidak disediakan rootfs Winlator dan tidak ikut di .tzst. Hapus dependensinya atau tambahkan ke GLIBC_EXTRA_LIBS."

# --- Versi glibc / libstdc++ minimum yang dibutuhkan, untuk release notes -------
glibc_req="$(objdump -T "$pkg"/usr/lib/*.so* | grep -oE 'GLIBC_[0-9]+(\.[0-9]+)+' | sed 's/GLIBC_//' | sort -Vu | tail -n1 || true)"
glibcxx_req="$(objdump -T "$lib" | grep -oE 'GLIBCXX_[0-9]+(\.[0-9]+)+' | sed 's/GLIBCXX_//' | sort -Vu | tail -n1 || true)"

{
	echo "GLIBC_REQUIRED=$glibc_req"
	echo "GLIBCXX_REQUIRED=$glibcxx_req"
	echo "GLIBC_NEEDED=${needed% }"
	echo "GLIBC_EXTRA_LIBS=${bundled# }"
	echo "GLIBC_BUILD_HOST=$(. /etc/os-release && echo "$PRETTY_NAME")"
	echo "GLIBC_ICD_LIBRARY_PATH=$icd_path"
} > "$info"

echo "Packing $(basename "$out") ..."
mkdir -p "$(dirname "$out")"
tar -C "$pkg" --zstd -cf "$out" ./usr
tar --zstd -tvf "$out"
echo "--- ICD:"
cat "$pkg/usr/share/vulkan/icd.d/freedreno_icd.aarch64.json"
echo "Needs: $needed"
echo "Needs glibc >= ${glibc_req:-?}"
echo "Needs libstdc++ GLIBCXX >= ${glibcxx_req:-none (not linked dynamically)}"
