# AGENTS.md

## プロジェクト概要

**SnapLite** — CleanShot X の「撮る → すぐ使う / 貼る / 整える」体験を参考に、スクリーンショット（Quick Access Overlay + D&D / Pin Screenshot / 注釈・背景仕上げ）・画面のみの録画・OCR に絞った macOS ネイティブアプリ（Swift / AppKit、外部依存なし）。

## モジュール構成

`Package.swift` は以下の 3 ターゲットで構成される:

- **`SnapLiteCore`** (`Sources/SnapLiteCore/`): UI ウィンドウに依存しないドメインロジック・純粋関数・永続化・API クライアント層。単体テストはこのターゲットのみをテストする。
  - `SnapLiteError.swift`: 統一エラー型 `SnapLiteError`
  - `LaunchMode.swift`: CLI 引数パーサ（`--demo`, `--self-check`, `--touch-clipboard`, `--recording-check`, `--recording-fixture`）
  - `Annotation.swift`: `Tool`（選択・矢印・枠・ハイライト・番号・文字・モザイク・切り抜き）、`StrokeWidthPreset`、`ColorPalette`、`Mark`（ヒットテスト・平行移動）、`CanvasGeometry`
  - `BackgroundStyle.swift`: CleanShot X 風グラデーション背景（Sunset / Ocean / Lavender / Mint / Midnight）・余白・角丸・影の設定型
  - `CaptureDocument.swift`: 非破壊スナップショットベースの注釈・切り抜き・背景・Undo/Redo・遅延モザイク生成・PNG 書き出し
  - `CaptureHistory.swift`: ローカル撮影履歴の永続化（`CaptureHistoryStore`）
  - `DemoFixture.swift`: 検証・デモ用の合成ドキュメント生成
  - `OCRSettings.swift`: `OCRProvider`, `OCRSettings`（`UserDefaults` 注入対応）
  - `KeyStore.swift`: `SecretStore` プロトコルと `KeychainSecretStore`
  - `OCRService.swift`: Apple Vision ローカル OCR・Gemini REST API クライアント（`DataTransport` 注入対応）
  - `RecordingRegion.swift`: ディスプレイ座標変換・H.264 出力サイズ計算
  - `RecordingFile.swift`: MP4 トラック検証・アトミック保存
  - `SmokeReport.swift`: `--self-check` の構造化 JSON レポート型
- **`SnapLite`** (`Sources/SnapLite/`): `@main` を含む AppKit UI・キャプチャ・録画・検証ハーネス層。
  - `App/`: `SnapLiteMain.swift`, `AppDelegate.swift`, `HotKeyManager.swift`
  - `Capture/`: `ScreenCaptureRunner.swift`
  - `UI/`: `UIHelpers.swift`, `QuickAccessOverlayController.swift`, `PinnedWindowController.swift`, `CanvasView.swift`, `EditorController.swift`, `OCRResultWindowController.swift`, `WelcomeWindowController.swift`, `SettingsController.swift`
  - `Recording/`: `RegionSelectionView.swift`, `RegionRecorder.swift`, `RecordingController.swift`
  - `Verification/`: `SmokeCheck.swift`, `RecordingCheck.swift`
- **`SnapLiteCoreTests`** (`Tests/SnapLiteCoreTests/`): `SnapLiteCore` に対する XCTest 群（`@main` を持つ `SnapLite` 実行ターゲットには依存させない）。

## AI 確認・検証ワークフロー

コード変更後は、以下のコマンドを順にまたは一括で実行して確認する。

### 1. 単体テストのみ（最速）
```sh
./scripts/test.sh
./scripts/test.sh --filter OCRTests   # 特定テストに絞り込む場合
```

### 2. 一括検証（テスト + デバッグビルド + 非破壊 self-check）
```sh
./scripts/verify.sh
```
実行内容:
1. `./scripts/test.sh` で `SnapLiteCoreTests` を全件実行
2. `./scripts/build.sh --debug` で `dist/SnapLite.app` をビルド・アドホック署名
3. `dist/SnapLite.app/Contents/MacOS/SnapLite --self-check verification/latest` を実行

生成物（`verification/latest/` 配下、`.gitignore` 対象）:
- `report.json`: 各チェック項目（`passed: true/false`）、生成ファイル、出力寸法・注釈数・OCR文字数
- `result.txt`: 1行サマリ
- `ocr.txt`: Apple Vision による実認識テキスト
- `welcome.png`, `quick-access.png`, `pinned.png`, `editor.png`, `annotated.png`, `annotated-background.png`, `ocr-window.png`, `settings.png`, `recording-panel.png`

### 3. UI 視覚確認と制限事項
`verification/latest/*.png` を画像として読み込み、`quick-access.png` / `pinned.png` / `editor.png` / `annotated-background.png` / `welcome.png` などの描画結果を確認する。
- **注意**: `SmokeCheck.render` は AppKit の `cacheDisplay` を使用しているため、macOS のバージョンによっては一部の OS 標準コントロール（ボタン、セグメントコントロール、ウィンドウ背景など）が写らない・透過することがある。OS コントロールを含む実画面の外観確認が必要な場合は、ビルド後に `open dist/SnapLite.app --args --demo` で目視確認する。

### 4. リリースビルド確認
```sh
./scripts/build.sh
```

### 5. 録画統合チェック（opt-in・画面収録権限が必要）
```sh
./scripts/verify.sh --with-recording
```

### サンドボックス実行時の挙動メモ
- `./scripts/test.sh` および `./scripts/build.sh` はエージェントの標準サンドボックス内でも `--disable-sandbox` とリポジトリ内キャッシュ指定（`.build/clang-cache`, `.build/module-cache`）によりそのまま完走する。
- `SnapLite --self-check`（および `./scripts/verify.sh` の step 3）は Apple Vision（`VNRecognizeTextRequest`）や WindowServer / XPC サービスに接続するため、標準サンドボックス内では `CVPixelBuffer` 作成エラー等で失敗する場合がある。その場合はテストとビルドをサンドボックス内で済ませたうえで、`dist/SnapLite.app/Contents/MacOS/SnapLite --self-check verification/latest` のみ権限を許可して実行する。

## 守るべき不変条件

- **ローカル完結・プライバシー保護**: 初期設定の OCR は Apple Vision（オフライン）を使用。Gemini API はユーザーが明示的に選択・キー保存した場合のみ通信し、API キーは macOS Keychain（`local.SnapLite.gemini`）のみに保存してファイルやログに出力しない。履歴 PNG もローカルの `~/Library/Application Support/SnapLite/History` のみに保存する。
- **元ピクセル寸法の維持**: 背景なし・切り抜きなしの書き出し PNG およびクリップボードコピーは元の画像ピクセル寸法を保持する。
- **非破壊検証**: `--self-check` は既定で隔離された名前付きペーストボード・一時 `UserDefaults` スイート・一時履歴ディレクトリ・インメモリ `SecretStore` を使い、ユーザーの一般クリップボードやアプリ設定・履歴・Keychain を書き換えない（一般クリップボードを検証したい場合のみ `--touch-clipboard` を明示する）。
- **録画時の除外**: `RegionRecorder` は自プロセスのウィンドウ（選択枠・HUD パネル）を `SCContentFilter` で除外し、音声は収録しない。
- **モジュール境界**: `SnapLiteCore` には `NSWindowController` / `NSStatusBar` 等のアプリライフサイクル依存を持ち込まない。テストターゲットは `SnapLiteCore` のみを参照する。
