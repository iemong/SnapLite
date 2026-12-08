# AGENTS.md

## プロジェクト概要

**SnapLite** — Cloud 機能を持たずローカル完結を基本としつつ、BYOK（Claude / OpenAI / Gemini API キー）と Local LLM（Ollama / LM Studio）、音声入力による指示書作成、そして Claude 等の AI がスクショへ構造化注釈（枠・矢印・ハイライト・番号・文字・モザイク・切り抜き・背景）を描画できる同梱 CLI `snaplite` を備えた macOS ネイティブアプリ（Swift / AppKit、外部依存なし）。

## モジュール構成

`Package.swift` は以下の 4 ターゲットで構成される:

- **`SnapLiteCore`** (`Sources/SnapLiteCore/`): UI ウィンドウに依存しないドメインロジック・純粋関数・永続化・AI クライアント層。単体テストはこのターゲットのみをテストする。
  - `SnapLiteError.swift`: 統一エラー型 `SnapLiteError`
  - `LaunchMode.swift`: CLI 引数パーサ（`--demo`, `--self-check`, `--touch-clipboard`, `--recording-check`, `--recording-fixture`）
  - `Annotation.swift`: `Tool`（選択・矢印・枠・ハイライト・番号・文字・モザイク・切り抜き）、`StrokeWidthPreset`、`ColorPalette`、`Mark`、`CanvasGeometry`
  - `AnnotationSpec.swift`: AI / CLI 向けの宣言的注釈 JSON 仕様 (`top-left` / `bottom-left`, `pixels` / `normalized`)、JSON Schema & Claude Tool Use 定義生成
  - `BackgroundStyle.swift`: グラデーション背景（Sunset / Ocean / Lavender / Mint / Midnight）・余白・角丸・影の設定型
  - `CaptureDocument.swift`: 非破壊スナップショットベースの注釈・切り抜き・背景・Undo/Redo・遅延モザイク生成・PNG 書き出し
  - `CaptureHistory.swift`: ローカル撮影履歴の永続化（`CaptureHistoryStore`）
  - `InstructionBriefFormatter.swift`: 音声/テキストメモ・注釈一覧・OCR から Markdown 指示書をローカル生成
  - `AISettings.swift`: `AIProviderKind`（`localOnly`, `ollama`, `openaiCompatible`, `anthropic`, `gemini`）、`AISettings`、プロバイダ別 `KeychainSecretStore`
  - `AIClient.swift`: マルチプロバイダ統一 Vision / Text クライアント（OCR・Markdown 指示書生成・AI 自動注釈 JSON 生成）
  - `OCRService.swift`: Apple Vision ローカル OCR（座標付き `localDetailed` 含む）・Gemini レガシークライアント
  - `OCRSettings.swift`, `KeyStore.swift`, `DemoFixture.swift`, `RecordingRegion.swift`, `RecordingFile.swift`, `SmokeReport.swift`
- **`SnapLite`** (`Sources/SnapLite/`): `@main` を含む AppKit UI・キャプチャ・音声入力・録画・検証ハーネス層。
  - `App/`: `SnapLiteMain.swift`, `AppDelegate.swift`, `HotKeyManager.swift`
  - `Capture/`: `ScreenCaptureRunner.swift`, `SpeechInputController.swift`
  - `UI/`: `UIHelpers.swift`, `QuickAccessOverlayController.swift`, `PinnedWindowController.swift`, `CanvasView.swift`, `InstructionPanelView.swift`, `EditorController.swift`, `OCRResultWindowController.swift`, `WelcomeWindowController.swift`, `SettingsController.swift`
  - `Recording/`: `RegionSelectionView.swift`, `RegionRecorder.swift`, `RecordingController.swift`
  - `Verification/`: `SmokeCheck.swift`, `RecordingCheck.swift`
- **`snaplite-cli`** (`Sources/snaplite-cli/`): アプリ同梱の AI / 自動化向け CLI バイナリ（ビルド時に `dist/SnapLite.app/Contents/Helpers/snaplite` および `dist/bin/snaplite` として配置）。
  - Tool Use 定義ファイル: `tools/claude-tools.json`
- **`SnapLiteCoreTests`** (`Tests/SnapLiteCoreTests/`): `SnapLiteCore` に対する XCTest 群（`@main` 実行ターゲットには依存させない）。

## AI 確認・検証ワークフロー

コード変更後は、以下のコマンドを順にまたは一括で実行して確認する。

### 1. 単体テストのみ（最速）
```sh
./scripts/test.sh
./scripts/test.sh --filter AnnotationSpecTests
```

### 2. 一括検証（テスト + アプリ&CLIビルド + self-check + CLI E2E）
```sh
./scripts/verify.sh
```
実行内容:
1. `./scripts/test.sh` で `SnapLiteCoreTests` を全件実行
2. `./scripts/build.sh --debug` で `dist/SnapLite.app`（`Contents/Helpers/snaplite` に CLI 同梱）と `dist/bin/snaplite` をビルド・署名
3. `dist/SnapLite.app/Contents/MacOS/SnapLite --self-check verification/latest` を実行
4. 同梱 `snaplite` CLI に対して `schema`, `inspect --ocr`, `annotate`, `brief` の E2E チェックを実行

生成物（`verification/latest/` 配下、`.gitignore` 対象）:
- `report.json`, `result.txt`, `ocr.txt`
- `welcome.png`, `quick-access.png`, `pinned.png`, `editor.png`, `editor-instruction.png`, `annotated.png`, `annotated-background.png`, `ocr-window.png`, `settings.png`, `recording-panel.png`
- CLI 成果物: `cli-tools.json`, `cli-inspect.json`, `cli-annotated.png`, `cli-annotate.json`, `cli-brief.md`

### 3. UI 視覚確認と制限事項
`verification/latest/*.png` を画像として読み込み、`quick-access.png` / `editor-instruction.png` / `annotated-background.png` / `cli-annotated.png` などの描画結果を確認する。
- **注意**: `SmokeCheck.render` は AppKit の `cacheDisplay` を使用しているため、macOS のバージョンによっては一部の OS 標準コントロールが写らない・透過することがある。実画面の完全な外観確認には `open dist/SnapLite.app --args --demo` を併用する。

### 4. リリースビルド確認
```sh
./scripts/build.sh
```

### サンドボックス実行時の挙動メモ
- `./scripts/test.sh` および `./scripts/build.sh` は標準サンドボックス内でもそのまま完走する。
- `SnapLite --self-check` および `snaplite inspect --ocr` / `snaplite brief --with-ocr` は Apple Vision（`VNRecognizeTextRequest`）や WindowServer に接続するため、標準サンドボックス内では `CVPixelBuffer` 作成エラー等で失敗する場合がある。その場合はテストとビルドをサンドボックス内で済ませたうえで、`--self-check` および `snaplite` の OCR 伴う確認のみ権限を許可して実行する。

## 守るべき不変条件

- **Cloud 機能なし・ローカル完結ベース**: クラウドストレージや共有 URL 機能は実装しない。ローカルのみ／Ollama 選択時は外部通信せず、外部 AI（Claude / OpenAI / Gemini）利用時も明示実行時のみ画像を送信する。API キーは macOS Keychain のみに保存する。
- **元ピクセル寸法の維持**: 背景なし・切り抜きなしの書き出し PNG およびクリップボードコピーは元の画像ピクセル寸法を保持する。
- **非破壊検証**: `--self-check` は既定で隔離された名前付きペーストボード・一時 `UserDefaults` スイート・一時履歴ディレクトリ・インメモリ `SecretStore` を使い、ユーザー環境を書き換えない。
- **録画時の除外**: `RegionRecorder` は自プロセスのウィンドウを `SCContentFilter` で除外し、音声は収録しない。
- **モジュール境界**: `SnapLiteCore` には `NSWindowController` / `NSStatusBar` 等のアプリライフサイクル依存を持ち込まない。テストターゲットは `SnapLiteCore` のみを参照する。
