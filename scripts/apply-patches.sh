#!/usr/bin/env bash
#
# Terapkan patch (.patch / .diff / .py) dari satu folder ke source Mesa.
#
# Pakai:
#   apply-patches.sh <mesa_dir> <patch_dir> <applied_log> <skipped_log>
#
# - Urutan: nama file (LC_ALL=C), jadi pakai prefix angka kalau urutan penting.
# - File lain (.off, README, sub folder) diabaikan.
# - Patch yang tidak cocok dengan Mesa terpilih DILEWATI dan source dikembalikan
#   persis seperti sebelum patch itu, sehingga satu patch usang tidak menggagalkan
#   build dan tidak meninggalkan file setengah terubah.
# - Patch yang jalan tapi tidak mengubah apa pun (sudah ada di upstream, atau
#   anchor-nya tidak cocok lagi) juga dicatat sebagai dilewati.
# - Log di-append (pemanggil yang mengosongkannya).
#
# Env opsional:
#   REQUIRE="a.py b.patch"   exit 1 kalau patch tsb tidak berhasil diterapkan.

set -uo pipefail

[ "$#" -eq 4 ] || { echo "pakai: $0 <mesa_dir> <patch_dir> <applied_log> <skipped_log>" >&2; exit 2; }

mesa_dir="$(cd "$1" && pwd)"
applied_log="$(realpath -m "$3")"
skipped_log="$(realpath -m "$4")"
touch "$applied_log" "$skipped_log"

if ! patch_dir="$(cd "$2" 2>/dev/null && pwd)"; then
	echo "Folder patch '$2' tidak ada, tidak ada yang diterapkan."
	exit 0
fi

git config --global --add safe.directory "$mesa_dir" 2>/dev/null || true

# Hash tree (file ter-track + baru) saat ini. Dipakai untuk snapshot/restore dan
# untuk mendeteksi patch yang tidak mengubah apa pun.
state() {
	git -C "$mesa_dir" add -A >/dev/null 2>&1
	git -C "$mesa_dir" write-tree
}

files=()
while IFS= read -r f; do
	files+=("$f")
done < <(find "$patch_dir" -maxdepth 1 -type f \( -name '*.patch' -o -name '*.diff' -o -name '*.py' \) | LC_ALL=C sort)

if [ "${#files[@]}" -eq 0 ]; then
	echo "Tidak ada patch di $patch_dir"
fi

for f in "${files[@]}"; do
	name="$(basename "$f")"
	desc="$(grep -m1 -E '^(#[[:space:]]*)?Subject:' "$f" | tr -d '\r' \
		| sed -E 's/^(#[[:space:]]*)?Subject:[[:space:]]*(\[PATCH[^]]*\][[:space:]]*)?//' || true)"
	[ -n "$desc" ] || desc="$name"

	echo "=========================================="
	echo "Checking patch: $name"

	before="$(state)"
	reason=""

	case "$f" in
	*.patch|*.diff)
		if git -C "$mesa_dir" apply --check --ignore-whitespace "$f" 2>/dev/null; then
			git -C "$mesa_dir" apply --ignore-whitespace --verbose "$f" || reason="git apply gagal"
		elif (cd "$mesa_dir" && patch -p1 -N --dry-run --silent < "$f" >/dev/null 2>&1); then
			echo "git apply menolak $name, memakai patch (fuzz)"
			(cd "$mesa_dir" && patch -p1 -N < "$f") || reason="patch (fuzz) gagal"
		else
			reason="konflik / sudah ada di upstream"
		fi
		;;
	*.py)
		out="$(cd "$mesa_dir" && python3 "$f" 2>&1)"
		rc=$?
		echo "$out"
		if [ "$rc" -ne 0 ]; then
			reason="script keluar dengan kode $rc: $(printf '%s' "$out" | tail -n1)"
		fi
		;;
	esac

	if [ -n "$reason" ]; then
		echo "STATUS: SKIPPED ($name): $reason"
		git -C "$mesa_dir" read-tree --reset -u "$before"
		git -C "$mesa_dir" clean -q -fd
		echo "- \`${name}\` — ${desc} *(skipped: ${reason})*" >> "$skipped_log"
	elif [ "$(state)" = "$before" ]; then
		echo "STATUS: NO CHANGE ($name)"
		echo "- \`${name}\` — ${desc} *(skipped: no change / already in upstream)*" >> "$skipped_log"
	else
		echo "STATUS: APPLIED ($name)"
		echo "- \`${name}\` — ${desc}" >> "$applied_log"
	fi
done

rc=0
for req in ${REQUIRE:-}; do
	if ! grep -q -F "\`${req}\`" "$applied_log"; then
		echo "::error::Patch wajib '$req' tidak berhasil diterapkan ke Mesa ini." >&2
		rc=1
	fi
done
exit "$rc"
