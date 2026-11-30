# screenSaverReCreate — GlassFlipClock

Custom macOS Screen Saver (`.saver`) bergaya **3D Frosted Glassmorphism** tanpa garis tengah dengan transisi angka mulus, background soft-blur wallpaper desktop aktif, dan pill **Spotify Now Playing** (read-only).

## Fitur
- **Wallpaper Background Sync & Soft Blur:** Otomatis menyalin wallpaper desktop aktif saat build ke dalam bundle `.saver` (kompatibel dengan App Sandbox `WallpaperLegacyExtension.appex`), default memakai **Soft Blur** ringan yang bisa diubah di `Configure...`, plus pemilihan gambar custom.
- **Seamless 3D Glass Panels (Tanpa Garis Tengah):** Tiga panel kaca translusen dengan diagonal specular sheen, bevel tepi atas/bawah, dan bayangan 3D tanpa garis lipatan tengah.
- **3 Gaya Transisi Elegan:**
  - **Depth Slide (Elegant)** *(default)*
  - **Soft Dissolve**
  - **Subtle 3D Tilt**
- **Spotify Now Playing Pill (Read-Only):** Menampilkan judul lagu, artis, dan status playing/paused di dalam pill kaca di bawah jam (terima update real-time `PlaybackStateChanged`, serta langsung tersinkron saat dipicu lewat Raycast Script Command).
- **Pengaturan Lengkap (`Configure...`):** Format **12h/24h**, **4 Preset Tema Kaca**, **3 Mode Background**, toggle kartu **Detik**, **Tanggal**, **Spotify Now Playing**, serta custom **Signature**.

## Cara Build & Install
```bash
bash scripts/build.sh
```
Setelah selesai, buka **System Settings → Wallpaper → Screen Saver...** dan pilih **GlassFlipClock** di kategori *Other*, atau jalankan `open build/PreviewRunner.app` untuk preview interaktif dalam jendela biasa.

## Integrasi Raycast (`Glass Lock Screen`)
Folder [raycast/](raycast/glass-lock.sh) berisi Script Command `Glass Lock Screen` yang langsung menyalakan **GlassFlipClock.saver** (otomatis mengunci Mac jika *Require password after screen saver begins* = *Immediately*) sekaligus menyinkronkan lagu Spotify yang sedang diputar:
1. Buka **Raycast → Settings (`⌘,`) → Extensions → Script Commands**.
2. Klik **`+` → Add Directories** dan pilih folder `raycast/` di repo ini.
3. Pasang hotkey favoritmu (misalnya **`⌃⌥Q`** atau **`⌘⇧L`**) pada command **`Glass Lock Screen`**.
