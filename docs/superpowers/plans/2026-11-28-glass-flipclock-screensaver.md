# GlassFlipClock Screen Saver Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a custom, ad-free macOS `.saver` screen saver (`GlassFlipClock.saver`) featuring the user's active desktop wallpaper background, 3D Glassmorphism flip-clock cards for hours/minutes/seconds, optional date & AM/PM & personal signature, and a full `Configure...` settings sheet.

**Architecture:** Pure Swift + AppKit + QuartzCore + CoreImage Mach-O bundle (`CFBundlePackageType = BNDL`, `NSPrincipalClass = GlassFlipClockView`) compiled directly with `swiftc` from Xcode Command Line Tools and ad-hoc signed with `codesign`. To comply with macOS `WallpaperLegacyExtension.appex` App Sandbox restrictions (which restrict reads/writes to `/Library/Screen Savers/` and `~/Library/Screen Savers/`), `scripts/build.sh` syncs and converts the active desktop wallpaper into `Contents/Resources/default-wallpaper.jpg`, while `ConfigureSheetController` supports Powerbox `NSOpenPanel` selection persisted via `ScreenSaverDefaults`.

**Tech Stack:** Swift 5.8.1, AppKit, ScreenSaver.framework, QuartzCore (`CATransform3D`, `CABasicAnimation`), CoreImage (`CIGaussianBlur`), `sips`, `codesign`.

---

## File Structure

- `Sources/ThemeConfig.swift`: Glass theme presets (`GlassTheme`), background display modes (`BackgroundMode`), `ClockSettings` model backed by `ScreenSaverDefaults` (with injectable `UserDefaults` for unit testing), and `TimeSnapshot` / `ClockLayoutMetrics` pure logic helpers.
- `Sources/GlassFlipCardView.swift`: 3D glassmorphism digit card (`CALayer` specular gradient, beveled border, center hinge, elevation shadow) and 2-phase perspective `CATransform3D` split-flap animator (`m34 = -1.0 / 900.0`) with dynamic flap shading.
- `Sources/GlassFlipClockView.swift`: `@objc(GlassFlipClockView)` subclass of `ScreenSaverView`, managing wallpaper loading + CoreImage blur/vignette cache, responsive 2-card or 3-card layout, date header, custom signature footer, and precision time tick loop.
- `Sources/ConfigureSheetController.swift`: Programmatic `NSWindow` settings sheet (`12/24h`, toggle seconds, toggle date, theme selector, background mode selector, `NSOpenPanel` wallpaper picker + reset, custom signature field, live change notification).
- `Resources/Info.plist`: `.saver` bundle metadata (`NSPrincipalClass = GlassFlipClockView`).
- `Tests/GlassFlipClockTests.swift`: Standalone Swift unit tests covering `TimeSnapshot` formatting (12h/24h, AM/PM, `+0.5s` boundary), `ClockSettings` persistence roundtrip, and `ClockLayoutMetrics` sizing.
- `PreviewRunner/main.swift`: Standalone macOS AppKit preview & screenshot harness (`--render-test <output.png>` and interactive window + config sheet test).
- `scripts/build.sh`: Compiles unit tests, compiles `PreviewRunner`, builds `GlassFlipClock.saver` bundle, syncs active desktop wallpaper, ad-hoc signs with `codesign`, and installs to `~/Library/Screen Savers/GlassFlipClock.saver`.

---

### Task 1: Core Models, Time Helper, Layout Metrics & Unit Tests

**Files:**
- Create: `Sources/ThemeConfig.swift`
- Create: `Tests/GlassFlipClockTests.swift`

- [ ] **Step 1: Write `Sources/ThemeConfig.swift` and `Tests/GlassFlipClockTests.swift`** with `GlassTheme`, `BackgroundMode`, `ClockSettings`, `TimeSnapshot`, and `ClockLayoutMetrics`, plus unit tests validating 12h/24h formatting, AM/PM, persistence roundtrip, and 2-vs-3 card geometry.
- [ ] **Step 2: Compile and run unit tests** via `swiftc Sources/ThemeConfig.swift Tests/GlassFlipClockTests.swift -o build/GlassFlipClockTests && ./build/GlassFlipClockTests`. Verify all assertions pass.

### Task 2: 3D Glassmorphism Flip Card (`Sources/GlassFlipCardView.swift`)

**Files:**
- Create: `Sources/GlassFlipCardView.swift`

- [ ] **Step 1: Implement `GlassFlipCardView`** with layered glassmorphism styling (frosted translucent base, specular highlight gradient, 3D beveled border, split hinge line, optional `AM`/`PM` badge), `updateTheme(_:)`, and `setText(_:period:animated:)` using `CGContext` layer snapshots and 2-phase `CATransform3D` (`m34 = -1.0 / 900.0`) rotation with shadow overlay.

### Task 3: Main ScreenSaverView & Wallpaper Pipeline (`Sources/GlassFlipClockView.swift`)

**Files:**
- Create: `Sources/GlassFlipClockView.swift`

- [ ] **Step 1: Implement `@objc(GlassFlipClockView) final class GlassFlipClockView: ScreenSaverView`** handling:
  - Wallpaper loading (custom image `Data` from settings -> bundled `default-wallpaper.jpg` fallback) + `CIGaussianBlur` / vignette caching per frame size.
  - Responsive layout for 2 cards (HH:MM) or 3 cards (HH:MM:SS), date header (`Sat, Nov 28`), and optional signature footer.
  - `animationTimeInterval = 0.5` with `lastRenderedSecond` guard so only changed cards animate smoothly.
  - `hasConfigureSheet = true` and `configureSheet` lifecycle + live reload on settings change.

### Task 4: Programmatic Configure Sheet (`Sources/ConfigureSheetController.swift`)

**Files:**
- Create: `Sources/ConfigureSheetController.swift`

- [ ] **Step 1: Implement `ConfigureSheetController`** building a clean macOS dark-glass settings `NSWindow` with controls for Time Format (12h/24h), Show Seconds, Show Date, Glass Theme, Background Mode (Sharp / Soft Blur / Dark Dimmed), Choose Custom Wallpaper (`NSOpenPanel`), Reset Wallpaper, and Custom Signature text, persisting to `ScreenSaverDefaults` and closing cleanly via `sheetParent?.endSheet` / `NSApp.endSheet`.

### Task 5: Bundle Metadata, Preview Runner & Build Script

**Files:**
- Create: `Resources/Info.plist`
- Create: `PreviewRunner/main.swift`
- Create: `scripts/build.sh`

- [ ] **Step 1: Create `Resources/Info.plist`** with `CFBundlePackageType = BNDL`, `NSPrincipalClass = GlassFlipClockView`, `LSMinimumSystemVersion = 12.0`.
- [ ] **Step 2: Create `PreviewRunner/main.swift`** supporting both interactive desktop window preview (`Configure...` test button) and `--render-test <path.png>` headless snapshot rendering.
- [ ] **Step 3: Create `scripts/build.sh`** that runs unit tests, builds `GlassFlipClock.saver` (`-parse-as-library -emit-library -Xlinker -bundle`), syncs the user's active wallpaper into `Contents/Resources/default-wallpaper.jpg`, signs with `codesign --force --sign -`, and installs to `~/Library/Screen Savers/GlassFlipClock.saver`.

### Task 6: Build, Visual Verification & Installation Check

- [ ] **Step 1:** Run `bash scripts/build.sh` and confirm unit tests pass, `.saver` builds cleanly, `plutil -lint` passes, and `codesign -v` passes.
- [ ] **Step 2:** Run `./build/PreviewRunner --render-test build/preview-check.png` and inspect `build/preview-check.png` via `read_file` to visually verify the 3D glassmorphism cards, active wallpaper background, date, and typography.
- [ ] **Step 3:** Verify `GlassFlipClock.saver` is installed in `~/Library/Screen Savers/GlassFlipClock.saver` and exports `_OBJC_CLASS_$_GlassFlipClockView`.
