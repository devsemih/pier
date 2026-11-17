#!/bin/zsh
# Records the scripted demo tour and turns it into the README GIFs (dark and light).
# Uses made-up servers, so nothing from your machine ends up in the GIF.
#
#   scripts/make-gif.sh
#
# Needs ffmpeg (brew install ffmpeg).
set -euo pipefail
cd "$(dirname "$0")/.."

WIDTH="${GIF_WIDTH:-640}"
OUT=docs/images
WORK=build/gif
mkdir -p "$OUT" "$WORK"

xcodegen generate >/dev/null
xcodebuild -project Pier.xcodeproj -scheme Pier -configuration Debug -derivedDataPath build/DerivedData build -quiet
APP=build/DerivedData/Build/Products/Debug/Pier.app/Contents/MacOS/Pier

for mode in dark light; do
  echo "› Recording ($mode)"
  rm -rf "$WORK/$mode"
  pkill -x Pier 2>/dev/null || true
  "$APP" -demo YES -tour YES -record "$PWD/$WORK/$mode" -appearance "$mode" >/dev/null 2>&1

  # Frames are 2x and include a shadow margin around the card; trim it to a comfortable border
  echo "› Encoding ($mode)"
  ffmpeg -loglevel error -y -f concat -safe 0 -i "$WORK/$mode/frames.ffconcat" \
    -vf "fps=25,scale=${WIDTH}:-1:flags=lanczos,split[a][b];[a]palettegen=max_colors=256:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=4:diff_mode=rectangle" \
    -loop 0 "$OUT/demo-$mode.gif"
  ls -lh "$OUT/demo-$mode.gif" | awk '{print "  " $5 "  " $9}'
done
