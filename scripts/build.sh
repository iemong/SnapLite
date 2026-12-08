#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/module-cache"
swift build -c release --disable-sandbox
app="$PWD/dist/SnapLite.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/SnapLite "$app/Contents/MacOS/SnapLite"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>SnapLite</string>
<key>CFBundleDisplayName</key><string>SnapLite</string>
<key>CFBundleIdentifier</key><string>local.SnapLite</string>
<key>CFBundleExecutable</key><string>SnapLite</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSScreenCaptureUsageDescription</key><string>スクリーンショット、録画、OCRのために選択した画面を取得します。</string>
<key>NSMicrophoneUsageDescription</key><string>録画でマイクを選択した場合に音声を収録します。</string>
</dict></plist>
PLIST
codesign --force --sign - "$app"
printf 'Built: %s\n' "$app"
