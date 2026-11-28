# screenSaverReCreate — GlassFlipClock

Custom macOS Screen Saver (`.saver`) dengan kartu jam **3D Glassmorphism** dan efek lipatan **3D Flip** untuk **Jam, Menit, dan Detik**, di atas background wallpaper desktop aktif.

## Fitur
- **Wallpaper Background Sync:** Otomatis menyalin wallpaper desktop aktif saat build ke dalam bundle `.saver` (kompatibel dengan App Sandbox `WallpaperLegacyExtension.appex`), plus dukungan memilih gambar custom di menu `Configure...`.
- **3D Glassmorphism Flip Cards:** Kartu kaca transparan berlapis dengan specular sheen, beveled border, bayangan 3D, dan animasi flip perspektif (`CATransform3D` dengan `m34`) saat **jam, menit, dan detik** berubah.
- **Pengaturan Lengkap (`Configure...`):**
  - Format waktu **12-Hour (AM/PM)** atau **24-Hour**
  - **4 Preset Tema Kaca:** Clear Frost, Obsidian Smoke, Warm Amber, Ocean Glass
  - **3 Mode Background:** Wallpaper (Sharp), Wallpaper (Soft Blur), Wallpaper (Dark Dimmed)
  - Toggle kartu **Detik** dan header **Tanggal**
  - Custom **Signature** teks di bawah jam

## Cara Build & Install
```bash
bash scripts/build.sh
```
Setelah selesai, buka **System Settings → Screen Saver** dan pilih **GlassFlipClock** (atau jalankan `open build/PreviewRunner.app` untuk preview langsung di jendela macOS).
