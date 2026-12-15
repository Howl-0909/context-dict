#!/bin/bash
# 从 AppIcon.svg 生成 AppIcon.icns（需要 Google Chrome 用于渲染 SVG）
set -euo pipefail
cd "$(dirname "$0")"

SVG="AppIcon.svg"
MASTER="AppIcon-1024.png"
CHROME="/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
ICONSET="AppIcon.iconset"

"$CHROME" --headless=new --disable-gpu --hide-scrollbars \
  --default-background-color=00000000 --window-size=1024,1024 \
  --screenshot="$MASTER" "file://$(pwd)/$SVG" >/dev/null 2>&1

rm -rf "$ICONSET"
mkdir -p "$ICONSET"
python3 - "$MASTER" "$ICONSET" <<'PY'
import sys
from PIL import Image
master, out = sys.argv[1], sys.argv[2]
im = Image.open(master).convert("RGBA")
sizes = {
    "icon_16x16.png": 16, "icon_16x16@2x.png": 32,
    "icon_32x32.png": 32, "icon_32x32@2x.png": 64,
    "icon_128x128.png": 128, "icon_128x128@2x.png": 256,
    "icon_256x256.png": 256, "icon_256x256@2x.png": 512,
    "icon_512x512.png": 512, "icon_512x512@2x.png": 1024,
}
for name, size in sizes.items():
    im.resize((size, size), Image.LANCZOS).save(f"{out}/{name}")
PY

iconutil -c icns "$ICONSET" -o ../AppIcon.icns
rm -rf "$ICONSET"
echo "已生成：$(cd .. && pwd)/AppIcon.icns 与 $MASTER"
