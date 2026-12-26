#!/bin/bash
# Builds dist/Edgewise.app. Set UNIVERSAL=1 for Apple silicon and Intel together (needs full Xcode).
set -euo pipefail
cd "$(dirname "$0")/.."

flags=(-c release)
[[ "${UNIVERSAL:-0}" == 1 ]] && flags+=(--arch arm64 --arch x86_64)
swift build "${flags[@]}"
binary="$(swift build "${flags[@]}" --show-bin-path)/Edgewise"

rm -rf dist
app=dist/Edgewise.app/Contents
mkdir -p "$app/MacOS" "$app/Resources" dist/icon.iconset
cp "$binary" "$app/MacOS/Edgewise"
"$binary" --render dist/preview

for size in 16 32 128 256 512; do
  sips -z $size $size dist/preview/icon.png --out "dist/icon.iconset/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) dist/preview/icon.png --out "dist/icon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns dist/icon.iconset -o "$app/Resources/Edgewise.icns"
rm -r dist/icon.iconset

cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>app.edgewise.mac</string>
  <key>CFBundleName</key><string>Edgewise</string>
  <key>CFBundleExecutable</key><string>Edgewise</string>
  <key>CFBundleIconFile</key><string>Edgewise</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --sign - dist/Edgewise.app
codesign --verify --strict dist/Edgewise.app
echo "Built $(pwd)/dist/Edgewise.app"
