# screenSaverReCreate — Spesifikasi & Hasil Inspeksi REA

Dokumen ini merangkum temuan reverse engineering (menggunakan **REA `rea-agents@6.10.1`**) dari aplikasi FlipClock yang terpasang di Mac ini, sebagai referensi untuk membangun ulang macOS Screen Saver (`.saver`) dengan desain kustom.

## 1. Lingkungan & Toolchain Terdeteksi
- **OS:** macOS `27.2.1` (`arm64-apple-darwin27.2.0`)
- **Compiler:** `/Library/Developer/CommandLineTools`
  - `Apple Swift 5.8.1`
  - `Apple clang 14.0.3`
  - *(Catatan: `xcodebuild` tidak tersedia karena hanya Command Line Tools yang terpasang; bundle `.saver` bisa dikompilasi langsung menggunakan `swiftc` / `clang` + `codesign`.)*

## 2. Arsitektur Referensi (dari FlipClock yang Terpasang)
- **Bundle aktif:** `~/Library/Screen Savers/FlipClock_Classic.saver` (`com.cuilingshi.flipclock.screensaver`, versi `4.0`, Mach-O Universal `x86_64` + `arm64`).
- **Host macOS:** Dijalankan oleh `WallpaperLegacyExtension.appex` (`com.apple.wallpaper.extension.legacy`), terdaftar pada konfigurasi `Idle` di `~/Library/Application Support/com.apple.wallpaper/Store/Index.plist` (`com.apple.wallpaper.choice.screen-saver`).
- **Principal Class (`Info.plist`):** `MacScreenSaverView` (subclass `ScreenSaverView` dari `ScreenSaver.framework`).

### Mekanisme Inti `FlipClock_Classic.saver`
1. **Timer & Sinkronisasi Waktu (`MacScreenSaverView`):**
   - `setAnimationTimeInterval:1.0` (dipanggil 1x per detik lewat `animateOneFrame`).
   - `checkoutCurrentTimeInfos` memakai `NSCalendarIdentifierGregorian` + `NSTimeZone.systemTimeZone`, membaca `[NSDate date]` ditambah `+0.5` detik agar pergantian detik presisi.
2. **Animasi Flip 3D (`FlipTwoNumberViewForMac`):**
   - Mengambil bitmap snapshot separuh atas & bawah angka lama dan separuh bawah angka baru (`bitmapImageRepForCachingDisplayInRect:` + `cacheDisplayInRect:toBitmapImageRep:`).
   - Paruh atas angka lama dirotasi via `CABasicAnimation` keyPath `"transform.rotation.x"` dengan `anchorPoint = (0.5, 1.0)` dari `0` ke `-π/2` rad (`0.2s`, `kCAMediaTimingFunctionEaseIn`).
   - Setelah selesai (`animationDidStop:finished:`), paruh bawah angka baru dirotasi pada `"transform.rotation.x"` dengan `anchorPoint = (0.5, 0.0)` dari `+π/2` rad ke `0` (`0.2s`, `kCAMediaTimingFunctionLinear`).
3. **Preferensi (`ScreenSaverDefaults`):**
   - Disimpan lewat `ScreenSaverDefaults` dan ditampilkan melalui `configureSheet` (`hasConfigureSheet = YES`).

## 3. Target Rebuild (`screenSaverReCreate`)
- **Tujuan:** Membuat bundle `.saver` baru dari nol (clean-room) dengan desain visual kustom sesuai keinginan pengguna, bebas teks iklan/watermark maupun kunci "Pro Features".
- **Struktur yang direncanakan:**
  - `src/` — source Swift/AppKit (`ScreenSaverView` subclass, custom renderer/view, `configureSheet` NSWindow).
  - `Resources/` — `Info.plist`, font/aset kustom (jika ada), thumbnail preview.
  - `build.sh` — script compile Mach-O `.saver` bundle (`-emit-library` / bundle Mach-O) + ad-hoc `codesign` + opsi copy ke `~/Library/Screen Savers/`.
