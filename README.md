# SnapLite

**Cloud 機能を持たず、ローカル完結＋BYOK / Local LLM・音声指示書入力・AI 向け宣言的注釈 CLI (`snaplite`) 同梱に特化した** macOS ネイティブのスクリーンショット＆録画アプリです（Swift / AppKit 製、外部ライブラリなし）。

## 主な特徴

- **Cloud 機能なし**: 画像や録画をクラウドへ自動アップロードしません。すべて手元の Mac で完結します。
- **BYOK & Local LLM 対応**:
  - **ローカルのみ**: Apple Vision（OCR）+ Apple Speech（音声入力）+ Markdown 整形
  - **Ollama / LM Studio (OpenAI 互換)**: 手元の Local LLM（例: `http://localhost:11434/v1` + `gemma3:4b`）で OCR・指示書整形・自動注釈
  - **BYOK API**: 自分の API キー（Anthropic Claude / OpenAI / Google Gemini）を macOS Keychain に保存して利用可能
- **音声入力で指示書作成 + AI 自動注釈**:
  - エディタ右側の「指示書」パネル（`I` キー）からマイク音声入力（日本語/英語、オンデバイス認識優先）で修正指示をメモ
  - 「AI整形」でスクリーンショット・音声メモ・配置済み注釈・OCR をまとめた Markdown 指示書を生成（`MDコピー` / `画像+MD保存`）
  - 「AI注釈」で指示内容をもとに AI が枠・矢印・番号・ラベルを自動配置（すべて `⌘Z` でやり直し可能）
- **CleanShot X スタイルの撮影・編集体験**:
  - **Quick Access Overlay**: 左下スタック表示、サムネイルからの直接ドラッグ＆ドロップ
  - **Pin Screenshot**: 画面最前面ピン留め、スクロール拡大縮小、`Option` + スクロール透明度調整
  - **8 種の注釈＆背景仕上げ**: 選択/移動/削除 (`V`)、矢印 (`1`)、枠 (`2`)、ハイライト (`3`)、自動ナンバリング①②③ (`4`)、インライン文字 (`5`)、モザイク (`6`)、切り抜き (`7`)、グラデーション背景（Sunset / Ocean / Lavender / Mint / Midnight）
  - **画面録画**: 範囲録画（3秒カウントダウン、MP4、音声なし、`⌃⇧⌘7`）
  - **ローカル撮影履歴**: 直近 20 件をローカル保存しメニューバーから再利用
- **AI 向け CLI (`snaplite`) 同梱**:
  - Claude Code などの AI エージェントが画像の OCR 座標を取得し、宣言的 JSON やフラグで枠・矢印・番号・ハイライト・文字・背景を描画できます（Tool Use 定義: [tools/claude-tools.json](./tools/claude-tools.json)）。

## ビルドと起動

macOS 13 以降、Xcode / Swift 5.9 以降が必要です。

```sh
./scripts/build.sh
open dist/SnapLite.app
```

ビルドすると `dist/SnapLite.app`（内部 `Contents/Helpers/snaplite` に CLI 同梱）と `dist/bin/snaplite` が生成されます。初回利用時は macOS の画面収録・マイク・音声認識の権限を許可してください。

## 同梱 CLI (`snaplite`) の使い方

Claude などの AI がスクリーンショットへ枠や注釈を描画する基本ワークフロー:

```sh
# 1. 画像サイズと OCR ブロック座標 (top-left ピクセル原点) を取得
./dist/bin/snaplite inspect screenshot.png --ocr

# 2. クイックフラグまたは JSON (--spec / --stdin) で枠・矢印・番号・背景を描画
./dist/bin/snaplite annotate screenshot.png \
  --out annotated.png \
  --rect "120,240,300,48,red,4" \
  --counter "110,235,red,1" \
  --text "120,300,ボタンの余白を広げる,blue" \
  --background "sunset,64,16"

# 3. 音声メモやプロンプトから Markdown 指示書を生成（--ai で LLM 整形も可能）
./dist/bin/snaplite brief screenshot.png --note "右上のボタン色を変更" --with-ocr --out brief.md

# 4. Claude Tool Use 定義 / JSON Schema の出力
./dist/bin/snaplite schema --format anthropic
./dist/bin/snaplite schema --format json-schema
```

そのほか `snaplite ocr <image> [--provider local|ollama|openai|claude|gemini]` や `snaplite capture --out shot.png` も利用できます。

## 操作ショートカット

| 操作 | ショートカット / 方法 |
| --- | --- |
| 範囲撮影 | `⌃⇧⌘4` |
| ウィンドウ撮影（影なし） | `⌃⇧⌘5` |
| 範囲 OCR | `⌃⇧⌘6` |
| 画面録画（範囲・音声なし） | `⌃⇧⌘7` |
| 指示書パネル開閉 | エディタ内で `I` |
| ツール切替 | `V`（選択）, `1`〜`7`（矢印・枠・ハイライト・番号・文字・モザイク・切り抜き） |
| 選択注釈の削除 | `Delete` / `Backspace` |
| Undo / Redo / 保存 / コピー | `⌘Z` / `⇧⌘Z` / `⌘S` / `⌘C` |

## 構成・検証

- `Sources/SnapLiteCore/`: UI 非依存のコア・注釈仕様・AI クライアント・指示書整形・履歴管理
- `Sources/SnapLite/`: AppKit メニューバーアプリ・Quick Access・Pin・音声入力・エディタ・録画・検証ハーネス
- `Sources/snaplite-cli/`: 同梱 CLI (`snaplite`)
- `Tests/SnapLiteCoreTests/`: 単体テスト
- `tools/claude-tools.json`: Claude Tool Use 定義 JSON

```sh
# 単体テストのみ
./scripts/test.sh

# 単体テスト + ビルド + 非破壊 UI/OCR 自己検証 + 同梱 CLI E2E チェック
./scripts/verify.sh

# デモ画像でエディタを開く
open dist/SnapLite.app --args --demo
```

参考: [CleanShot X](https://cleanshot.com/)、[Anthropic Messages API](https://docs.anthropic.com/)、[Ollama OpenAI Compatibility](https://ollama.com/blog/openai-compatibility)、[Apple Vision](https://developer.apple.com/documentation/vision/recognizing-text-in-images)
