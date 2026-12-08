#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

CONFIGURATION="release"
while [[ $# -gt 0 ]]; do
    case "$1" in
        --debug)
            CONFIGURATION="debug"
            shift
            ;;
        --release)
            CONFIGURATION="release"
            shift
            ;;
        *)
            echo "Unknown option: $1" >&2
            exit 2
            ;;
    esac
done

export CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/module-cache"

swift build -c "$CONFIGURATION" --disable-sandbox

APP="$PWD/dist/SnapLite.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp ".build/$CONFIGURATION/SnapLite" "$APP/Contents/MacOS/SnapLite"

cat > "$APP/Contents/Info.plist" <<'PLIST'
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
</dict></plist>
PLIST

codesign --force --sign - "$APP"
printf 'Built (%s): %s\n' "$CONFIGURATION" "$APP"
