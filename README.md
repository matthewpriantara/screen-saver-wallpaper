# screenSaverReCreate — GlassFlipClock

Custom macOS Screen Saver (`.saver`) bergaya **kaca optik** dengan transisi per digit, wallpaper desktop aktif, dan pill **Now Playing**.

## Fitur
- **Wallpaper Background Sync & Soft Blur:** Otomatis menyalin wallpaper desktop aktif saat build ke dalam bundle `.saver` (kompatibel dengan App Sandbox `WallpaperLegacyExtension.appex`), default memakai **Soft Blur** ringan yang bisa diubah di `Configure...`, plus pemilihan gambar custom.
- **Panel Kaca Optik:** Wallpaper di balik kartu dan pill diperbesar sedikit dan diperhalus untuk meniru bias kaca. Pantulan di sepanjang tepi memberi kesan kaca tebal.
- **3 Gaya Transisi Elegan:**
  - **Depth Slide (Elegant)** *(default)*
  - **Soft Dissolve**
  - **Subtle 3D Tilt**
- **Now Playing:** Menampilkan judul lagu dan artis di bawah jam, dengan ikon untuk Spotify, Apple Music, YouTube, dan YouTube Music.
- **Pengaturan Lengkap (`Configure...`):** Format **12h/24h**, **4 Preset Tema Kaca**, **3 Mode Background**, toggle kartu **Detik**, **Tanggal**, **Now Playing**, serta custom **Signature**.

## Cara Build & Install
```bash
bash scripts/build.sh
```
Setelah selesai, buka **System Settings → Wallpaper → Screen Saver...** dan pilih **GlassFlipClock** di kategori *Other*, atau jalankan `open build/PreviewRunner.app` untuk preview interaktif dalam jendela biasa.

## YouTube Music

Putar lagu di tab `music.youtube.com` dan izinkan akses browser jika macOS menampilkan permintaan **Automation**. PreviewRunner memperbarui pill otomatis. Untuk screen saver, gunakan **Glass Lock Screen** di Raycast agar lagu tersinkron saat screen saver mulai.

Untuk membaca artis dan status putar atau jeda, aktifkan **Allow JavaScript from Apple Events** di menu **View → Developer** pada Brave atau Chrome, atau di **Safari → Settings → Developer**. Dengan izin Automation saja, pill dapat memakai judul tab jika judul lagunya tersedia. [Panduan Chromium](https://www.chromium.org/developers/applescript/) · [Panduan Safari](https://developer.apple.com/documentation/safari-developer-tools/developer-settings)

## Integrasi Raycast (`Glass Lock Screen`)
Script Command **Glass Lock Screen** menyalakan **GlassFlipClock.saver** dan menyinkronkan lagu yang sedang diputar. Mac terkunci otomatis jika *Require password after screen saver begins* disetel ke *Immediately*. [Script Raycast](raycast/glass-lock.sh)

1. Buka **Raycast → Settings (`⌘,`) → Extensions → Script Commands**.
2. Klik **`+` → Add Directories** dan pilih folder `raycast/` di repo ini.
3. Pasang hotkey favoritmu (misalnya **`⌃⌥Q`** atau **`⌘⇧L`**) pada command **`Glass Lock Screen`**.
