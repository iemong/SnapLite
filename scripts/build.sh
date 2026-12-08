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

swift build -c "$CONFIGURATION" --disable-sandbox --product SnapLite
swift build -c "$CONFIGURATION" --disable-sandbox --product snaplite-cli

APP="$PWD/dist/SnapLite.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Helpers" "$PWD/dist/bin"
cp ".build/$CONFIGURATION/SnapLite" "$APP/Contents/MacOS/SnapLite"
cp ".build/$CONFIGURATION/snaplite-cli" "$APP/Contents/Helpers/snaplite"
cp ".build/$CONFIGURATION/snaplite-cli" "$PWD/dist/bin/snaplite"
chmod +x "$APP/Contents/MacOS/SnapLite" "$APP/Contents/Helpers/snaplite" "$PWD/dist/bin/snaplite"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>SnapLite</string>
<key>CFBundleDisplayName</key><string>SnapLite</string>
<key>CFBundleIdentifier</key><string>local.SnapLite</string>
<key>CFBundleExecutable</key><string>SnapLite</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.2.0</string>
<key>CFBundleVersion</key><string>2</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
<key>NSScreenCaptureUsageDescription</key><string>スクリーンショット、録画、OCRのために選択した画面を取得します。</string>
<key>NSMicrophoneUsageDescription</key><string>撮影したスクリーンショットへの音声入力メモ・指示書作成のためにマイクを使用します。</string>
<key>NSSpeechRecognitionUsageDescription</key><string>音声入力から指示書テキストを作成するために音声認識を使用します。</string>
</dict></plist>
PLIST

codesign --force --sign - "$APP/Contents/Helpers/snaplite"
codesign --force --sign - "$APP"
codesign --force --sign - "$PWD/dist/bin/snaplite"
printf 'Built (%s): %s (CLI: %s)\n' "$CONFIGURATION" "$APP" "$PWD/dist/bin/snaplite"
