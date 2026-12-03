# TurnipNex — Mesa Turnip (Adreno 710)

Build otomatis driver Vulkan **Turnip** dari Mesa terbaru untuk **Adreno 710**, memakai GitHub Actions.
Mesa di-clone langsung dari upstream, patch di folder `patches/` diterapkan, lalu dikompilasi untuk
Android ARM64 dengan Android NDK dan dirilis otomatis ke tab **Releases**.

## Hasil build

| Item | Detail |
|---|---|
| File rilis | `turnip-v<versi>[-<tag>]-<commit>.zip` dan `turnip-v<versi>[-<tag>]-<commit>.tzst` |
| Format | ZIP Adreno Tools (`libvulkan_freedreno.so` + `meta.json`) |
| Vulkan | 1.4 (patch versi dibaca dari header Mesa) |
| Android | API 35, minimal API 30 |
| Toolchain | Android NDK r29 (clang + lld), meson `release`, `-Dstrip=true` |
| Optimasi | `-O3 -march=armv8.2-a+crypto+fp16+dotprod -mtune=cortex-a78 -ffast-math` |

Bagian `<tag>` (mis. `devel`) diambil dari `VERSION` Mesa dan hanya muncul bila ada: `27.0.0-devel` menjadi `turnip-v27.0.0-devel-25b1b40.zip`, sedangkan `26.1.2` menjadi `turnip-v26.1.2-25b1b40.zip` (nama rilis dan tag sama; hanya commit yang berubah). Release notes berisi info build, patch yang diterapkan, dan patch
yang dilewati.

## Cara build

1. Upload seluruh isi repo ini ke GitHub.
2. **Settings → Actions → General → Workflow permissions → Read and write**.
3. **Actions → Build Latest Mesa Turnip Driver → Run workflow**, lalu isi:
   - `mesa_ref`: branch, tag, atau commit Mesa (contoh: `main`, `26.0`, `mesa-26.0.0`). Default `main`.
4. Ambil file ZIP dari tab **Releases** (atau **Artifacts** pada run tersebut).

## Paket .tzst (Winlator)

`.tzst` untuk Winlator (rootfs glibc) dibuat oleh job terpisah: build native glibc di runner arm64
(`ubuntu-24.04-arm`), **bukan** dari build Android, karena `.so` bionic tidak bisa dimuat rootfs glibc.

- Input `build_tzst` (default aktif) pada workflow. Matikan jika hanya butuh `.zip`.
- Job `prepare` mengunci satu commit Mesa supaya `.zip` dan `.tzst` berasal dari source yang sama.
- Rilis hanya dibuat bila build Android dan glibc sukses (atau glibc dimatikan).
- Isi `.tzst`: `usr/lib/libvulkan_freedreno.so`, `usr/lib/libxcb-xfixes.so.0` (bila ditaut), dan
  `usr/share/vulkan/icd.d/freedreno_icd.aarch64.json`.
- `scripts/package-tzst.sh` menolak membuat paket jika `.so` bukan aarch64, masih menaut ke libc/liblog
  Android, atau butuh library yang tidak ada di rootfs Winlator.
- Patch umum di `patches/` dipakai kedua build. Patch khusus glibc ada di `patches/glibc/`
  (`01-winlator-wsi.py` wajib berhasil, `03-tu-override-heap-size.py`, `04-tu-linear-rgba8-msaa.patch`,
  `12-tu-z-bgra-off.py` yang mematikan default `TU_Z_BGRA_SWAP` di `.tzst`, karena deteksi Winlator di patch 12 umum tidak berfungsi di glibc; lihat bagian **Patch 12**).
- Repository variable opsional: `GLIBC_ICD_LIBRARY_PATH` (default `/data/data/com.winlator/files/rootfs/lib/libvulkan_freedreno.so`)
  dan `GLIBC_RUNNER` (default `ubuntu-24.04-arm`; gratis untuk repo Public).

## Cara pasang

Jangan diekstrak. Pasang file ZIP langsung lewat menu **GPU Driver** di emulator atau aplikasi
yang mendukung driver format Adreno Tools (Eden, Yuzu, Winlator Mod, dll).

## Patch

Semua patch ada di `patches/` dan diterapkan berurutan berdasarkan nama file:

| Patch | Fungsi |
|---|---|
| `01-u_gralloc-always-use-ubwc-detection.patch` | `u_gralloc` selalu memakai jalur deteksi UBWC, supaya gambar tidak rusak di gralloc Qualcomm baru yang tidak menyimpan magic `gmsm` |
| `02-tu-lrz-reuse-dont-care-in-sysmem.patch` | LRZ dipakai ulang untuk depth `DONT_CARE` saat rendering sysmem (A7xx/A8xx; env `TU_LRZ_REUSE_DONT_CARE=0` mematikannya) |
| `03-default-env.py` | Environment variable bawaan driver yang bisa ditimpa aplikasi: `default_env.conf` di storage aplikasi, env asli, atau properti `debug.mesa.*`. Isi bawaan dibaca dari `patches/default_env.conf` bila ada |
| `04-tu-z-mutable.py` | Image `MUTABLE_FORMAT` tetap tiled dan UBWC aktif (env `TU_Z_MUTABLE`, default 2) |
| `05-tu-z-lrz-rescue.py` | Menjaga LRZ tetap valid saat clear depth di dalam render pass (mode sysmem) |
| `06-tu-z-texfast.py` | Sampling tekstur lebih ringan: aniso off, LOD bias naik (env `TU_Z_TEXFAST`, `TU_Z_LODBIAS`) |
| `07-tu-z-bgra-swap.py` | Color swap WXYZ yang benar untuk B8G8R8A8 pada surface tiled (env `TU_Z_BGRA_SWAP`) |
| `08-tu-z-sysmem-only.py` | Paksa rendering sysmem secara default dan perbaiki bin-restore preamble |
| `09-tu-z-bgra-companion.py` | Pasangan patch 07: swap R/B di jalur tulis BGRA8 (shader, write mask, clear) |
| `12-tu-z-bgra-winlator-off.py` | Mematikan swap BGRA8 secara default saat driver `.zip` dipakai di Winlator CMOD (lihat penjelasan di bawah) |

Hanya file `.patch` dan `.py` yang diterapkan. File dengan akhiran lain (misalnya `.off`) diabaikan,
jadi tambahkan `.off` di belakang nama untuk menonaktifkan patch, dan hapus untuk mengaktifkannya lagi.

### Patch 12: swap BGRA8 dan Winlator

Patch `07` dan `09` menambahkan swap warna R/B untuk format `B8G8R8A8` lewat opsi lingkungan
`TU_Z_BGRA_SWAP` (default **aktif**). Swap ini benar untuk emulator seperti Eden, tetapi di dalam
Winlator membuat gambar berwarna kebiruan. Patch 12
hadir dalam dua versi, masing-masing untuk satu jenis Winlator dan format paketnya:

| | `patches/12-tu-z-bgra-winlator-off.py` | `patches/glibc/12-tu-z-bgra-off.py` |
|---|---|---|
| Format paket | `.zip` (Adreno Tools) | `.tzst` |
| Untuk | **Winlator CMOD** | **Winlator Bruno** (BrunoSX) |
| Build | Android (bionic) | glibc |
| Yang diubah | default `TU_Z_BGRA_SWAP` menjadi `!tu_z_is_winlator()` | default `TU_Z_BGRA_SWAP` menjadi `false` |
| Cara kerja | Saat driver dimuat, memeriksa `/proc/self/cmdline` dan `/proc/self/maps`. Bila ada baris yang memuat `winlator`, `/files/imagefs`, atau `/files/rootfs`, driver dianggap berjalan di Winlator. Hasil pemeriksaan disimpan sekali saja. | Tanpa deteksi. Driver glibc hanya dimuat oleh Winlator, jadi swap langsung mati. |
| Di Eden dan aplikasi lain | swap tetap **aktif** (perilaku asli patch 07/09) | tidak berlaku |
| Di Winlator | swap **mati** | swap **mati** |

Ringkasnya:
- `12-tu-z-bgra-winlator-off.py` untuk **Winlator CMOD**, paket **`.zip`** (pasang lewat menu GPU Driver).
- `12-tu-z-bgra-off.py` untuk **Winlator Bruno**, paket **`.tzst`** (diekstrak ke rootfs).

Kenapa perlu dua patch: deteksi Winlator di patch umum hanya dikompilasi saat `__ANDROID__`, dan
selalu menjawab "bukan Winlator" di build glibc. Tanpa patch glibc, `.tzst` tetap memakai swap aktif
dan gambar di Winlator berwarna biru.

Urutan penerapan di build glibc: patch umum di `patches/` jalan lebih dulu (termasuk patch 12 umum),
lalu `patches/glibc/12-tu-z-bgra-off.py` menimpa baris opsi yang tersisa (baik versi asli dari 07/09
maupun versi `!tu_z_is_winlator()`) menjadi `false`.

Kedua patch hanya mengubah nilai default pada tiga file: `fd6_format_table.c`, `tu_pipeline.cc`, dan
`tu_clear_blit.cc`. Nilai di lingkungan tetap menang, jadi `TU_Z_BGRA_SWAP=1` menyalakan swap dan
`TU_Z_BGRA_SWAP=0` mematikannya, apa pun hasil deteksi. Bila baris opsi dari patch 07/09 tidak
ditemukan (Mesa sudah berubah), patch dilewati dan dicatat di **Skipped Patches** pada release notes.

### Format patch

- `.patch`: diterapkan dengan `git apply`.
- `.py`: dijalankan dari root source Mesa. Skrip dianggap berhasil bila outputnya memuat kata `applied`.

Patch yang tidak cocok dengan Mesa yang dipilih **dilewati** dan dicatat di bagian
**Skipped Patches** pada release notes, jadi build tidak berhenti.

## Catatan

- Mesa harus sudah mendukung Adreno 7xx.
- Build ini eksperimental dan tidak didukung oleh Mesa upstream.
- Patch `04` sampai `09` adalah port dari Turnip-Z.
