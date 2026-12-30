#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_DIR="$ROOT_DIR/build"
SAVER_NAME="GlassFlipClock.saver"
SAVER_DIR="$BUILD_DIR/$SAVER_NAME"
INSTALL_DIR="$HOME/Library/Screen Savers/$SAVER_NAME"

mkdir -p "$BUILD_DIR"

echo "==> 1. Running unit tests..."
swiftc \
  "$ROOT_DIR/Sources/ThemeConfig.swift" \
  "$ROOT_DIR/Sources/GlassFlipCardView.swift" \
  "$ROOT_DIR/Sources/SpotifyNowPlaying.swift" \
  "$ROOT_DIR/Tests/GlassFlipClockTests.swift" \
  -framework AppKit \
  -framework ScreenSaver \
  -framework QuartzCore \
  -o "$BUILD_DIR/GlassFlipClockTests"
"$BUILD_DIR/GlassFlipClockTests"

echo "==> 2. Syncing active macOS desktop wallpaper..."
WALLPAPER_SRC="$(python3 - <<'PY'
import plistlib, pathlib, urllib.parse
idx = pathlib.Path.home() / "Library/Application Support/com.apple.wallpaper/Store/Index.plist"
if idx.exists():
    pl = plistlib.loads(idx.read_bytes())
    choices = pl.get("AllSpacesAndDisplays", {}).get("Desktop", {}).get("Content", {}).get("Choices", [])
    for ch in choices:
        cfg = ch.get("Configuration")
        if isinstance(cfg, bytes):
            dec = plistlib.loads(cfg)
            rel = dec.get("url", {}).get("relative", "")
            if rel.startswith("file://"):
                print(urllib.parse.unquote(rel[7:]))
                break
PY
)"

DEFAULT_WP_JPG="$BUILD_DIR/default-wallpaper.jpg"
if [[ -n "$WALLPAPER_SRC" && -f "$WALLPAPER_SRC" ]]; then
  echo "    Found active wallpaper: $WALLPAPER_SRC"
  sips -s format jpeg -s formatOptions 88 "$WALLPAPER_SRC" --out "$DEFAULT_WP_JPG" >/dev/null
else
  echo "    No active wallpaper file resolved; continuing without bundled wallpaper."
fi

echo "==> 3. Compiling $SAVER_NAME (arm64 + x86_64 universal bundle)..."
rm -rf "$SAVER_DIR"
mkdir -p "$SAVER_DIR/Contents/MacOS" "$SAVER_DIR/Contents/Resources"

SOURCES=(
  "$ROOT_DIR/Sources/ThemeConfig.swift"
  "$ROOT_DIR/Sources/GlassFlipCardView.swift"
  "$ROOT_DIR/Sources/SpotifyNowPlaying.swift"
  "$ROOT_DIR/Sources/GlassFlipClockView.swift"
  "$ROOT_DIR/Sources/ConfigureSheetController.swift"
)

swiftc "${SOURCES[@]}" \
  -module-name GlassFlipClock \
  -target arm64-apple-macosx12.0 \
  -parse-as-library \
  -emit-library \
  -Xlinker -bundle \
  -framework AppKit \
  -framework ScreenSaver \
  -framework QuartzCore \
  -framework CoreImage \
  -framework UniformTypeIdentifiers \
  -O \
  -o "$BUILD_DIR/GlassFlipClock-arm64"

swiftc "${SOURCES[@]}" \
  -module-name GlassFlipClock \
  -target x86_64-apple-macosx12.0 \
  -parse-as-library \
  -emit-library \
  -Xlinker -bundle \
  -framework AppKit \
  -framework ScreenSaver \
  -framework QuartzCore \
  -framework CoreImage \
  -framework UniformTypeIdentifiers \
  -O \
  -o "$BUILD_DIR/GlassFlipClock-x86_64"

lipo -create \
  "$BUILD_DIR/GlassFlipClock-arm64" \
  "$BUILD_DIR/GlassFlipClock-x86_64" \
  -output "$SAVER_DIR/Contents/MacOS/GlassFlipClock"

cp "$ROOT_DIR/Resources/Info.plist" "$SAVER_DIR/Contents/Info.plist"
if [[ -f "$DEFAULT_WP_JPG" ]]; then
  cp "$DEFAULT_WP_JPG" "$SAVER_DIR/Contents/Resources/default-wallpaper.jpg"
fi

if [[ -f "/Applications/Spotify.app/Contents/Resources/AppIcon.icns" ]]; then
  sips -z 64 64 -s format png "/Applications/Spotify.app/Contents/Resources/AppIcon.icns" --out "$BUILD_DIR/spotify-icon.png" >/dev/null
  cp "$BUILD_DIR/spotify-icon.png" "$SAVER_DIR/Contents/Resources/spotify-icon.png"
fi
if [[ -f "/System/Applications/Music.app/Contents/Resources/AppIcon.icns" ]]; then
  sips -z 64 64 -s format png "/System/Applications/Music.app/Contents/Resources/AppIcon.icns" --out "$BUILD_DIR/music-icon.png" >/dev/null
  cp "$BUILD_DIR/music-icon.png" "$SAVER_DIR/Contents/Resources/music-icon.png"
fi

echo "==> 4. Validating plist & ad-hoc signing..."
plutil -lint "$SAVER_DIR/Contents/Info.plist"
codesign --force --deep --sign - "$SAVER_DIR"
codesign --verify --verbose=2 "$SAVER_DIR"

echo "==> 5. Compiling PreviewRunner.app..."
PREVIEW_APP="$BUILD_DIR/PreviewRunner.app"
rm -rf "$PREVIEW_APP"
mkdir -p "$PREVIEW_APP/Contents/MacOS" "$PREVIEW_APP/Contents/Resources"
swiftc "${SOURCES[@]}" "$ROOT_DIR/PreviewRunner/main.swift" \
  -module-name PreviewRunner \
  -parse-as-library \
  -target arm64-apple-macosx12.0 \
  -framework AppKit \
  -framework ScreenSaver \
  -framework QuartzCore \
  -framework CoreImage \
  -framework UniformTypeIdentifiers \
  -O \
  -o "$PREVIEW_APP/Contents/MacOS/PreviewRunner"

cat > "$PREVIEW_APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>PreviewRunner</string>
    <key>CFBundleIdentifier</key>
    <string>com.matthewpriantara.glassflipclock.preview</string>
    <key>CFBundleName</key>
    <string>GlassFlipClock Preview</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>LSMinimumSystemVersion</key>
    <string>12.0</string>
    <key>NSAppleEventsUsageDescription</key>
    <string>GlassFlipClock reads track titles and artists from music apps and browser players for the Now Playing display.</string>
</dict>
</plist>
PLIST
if [[ -f "$DEFAULT_WP_JPG" ]]; then
  cp "$DEFAULT_WP_JPG" "$PREVIEW_APP/Contents/Resources/default-wallpaper.jpg"
fi
if [[ -f "$BUILD_DIR/spotify-icon.png" ]]; then
  cp "$BUILD_DIR/spotify-icon.png" "$PREVIEW_APP/Contents/Resources/spotify-icon.png"
fi
if [[ -f "$BUILD_DIR/music-icon.png" ]]; then
  cp "$BUILD_DIR/music-icon.png" "$PREVIEW_APP/Contents/Resources/music-icon.png"
fi

echo "==> 6. Installing to $INSTALL_DIR..."
mkdir -p "$HOME/Library/Screen Savers"
rm -rf "$INSTALL_DIR"
cp -R "$SAVER_DIR" "$INSTALL_DIR"

echo "DONE! Installed at: $INSTALL_DIR"
