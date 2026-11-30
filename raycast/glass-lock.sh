#!/usr/bin/env bash

# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title Glass Lock Screen
# @raycast.mode silent

# Optional parameters:
# @raycast.icon 🔒
# @raycast.packageName GlassFlipClock
# @raycast.description Start GlassFlipClock Screen Saver (locks Mac immediately) and sync current Spotify track

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HELPER="$ROOT_DIR/build/PreviewRunner.app/Contents/MacOS/PreviewRunner"

if [[ -x "$HELPER" ]]; then
  "$HELPER" --lock-with-spotify
else
  open -a /System/Library/CoreServices/ScreenSaverEngine.app
fi
