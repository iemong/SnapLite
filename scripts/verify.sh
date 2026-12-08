#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."

BUILD_FLAG="--debug"
OUT_DIR="$PWD/verification/latest"
WITH_RECORDING=false
TOUCH_CLIPBOARD=false

while [[ $# -gt 0 ]]; do
    case "$1" in
        --release)
            BUILD_FLAG="--release"
            shift
            ;;
        --debug)
            BUILD_FLAG="--debug"
            shift
            ;;
        --out)
            if [[ $# -lt 2 ]]; then
                echo "--out requires a directory path" >&2
                exit 2
            fi
            OUT_DIR="$2"
            shift 2
            ;;
        --with-recording)
            WITH_RECORDING=true
            shift
            ;;
        --touch-clipboard)
            TOUCH_CLIPBOARD=true
            shift
            ;;
        *)
            echo "Unknown option: $1" >&2
            exit 2
            ;;
    esac
done

echo "==> [1/4] Running unit tests"
./scripts/test.sh

echo "==> [2/4] Building SnapLite.app & snaplite CLI ($BUILD_FLAG)"
./scripts/build.sh "$BUILD_FLAG"

echo "==> [3/4] Running non-destructive UI & OCR self-check -> $OUT_DIR"
SELF_CHECK_ARGS=(--self-check "$OUT_DIR")
if [[ "$TOUCH_CLIPBOARD" == "true" ]]; then
    SELF_CHECK_ARGS+=(--touch-clipboard)
fi
"$PWD/dist/SnapLite.app/Contents/MacOS/SnapLite" "${SELF_CHECK_ARGS[@]}"

echo "==> [4/4] Running bundled snaplite CLI E2E check"
CLI="$PWD/dist/SnapLite.app/Contents/Helpers/snaplite"
"$CLI" schema --format anthropic > "$OUT_DIR/cli-tools.json"
"$CLI" inspect "$OUT_DIR/annotated.png" --ocr > "$OUT_DIR/cli-inspect.json"
"$CLI" annotate "$OUT_DIR/annotated.png" \
    --out "$OUT_DIR/cli-annotated.png" \
    --rect "75,160,545,65,blue,4" \
    --counter "65,155,red,3" \
    --text "635,168,CLI自動注釈,blue" \
    --background "ocean,48,14" > "$OUT_DIR/cli-annotate.json"
"$CLI" brief "$OUT_DIR/annotated.png" \
    --note "ボタンとタイトルの視認性を改善してください" \
    --with-ocr \
    --out "$OUT_DIR/cli-brief.md" > /dev/null

if [[ -f "$OUT_DIR/report.json" ]]; then
    echo "--- report.json ---"
    cat "$OUT_DIR/report.json"
fi

echo "--- generated PNGs ---"
find "$OUT_DIR" -maxdepth 1 -name '*.png' | sort

if [[ "$WITH_RECORDING" == "true" ]]; then
    echo "==> [opt-in] Running recording integration check -> $OUT_DIR/recording"
    "$PWD/dist/SnapLite.app/Contents/MacOS/SnapLite" --recording-check "$OUT_DIR/recording"
fi
