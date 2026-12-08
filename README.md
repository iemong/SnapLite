# SnapLite

CleanShot X の「撮る → すぐ使う / 貼る / 整える」を参考に、スクリーンショット・Quick Access Overlay・ピン留め・注釈＆背景仕上げ・画面のみの録画・OCR に絞った macOS アプリです。Swift / AppKit 製、外部ライブラリなしの独立した Swift Package として構成されています。

## 起動

macOS 13 以降、Xcode / Swift 5.9 以降が必要です。

```sh
./scripts/build.sh
open dist/SnapLite.app
```

メニューバーの照準アイコンから操作します。初回の撮影・録画時には macOS の画面収録権限を許可してください。設定後にアプリの再起動が必要になる場合があります。ローカル利用向けのアドホック署名です（Developer ID 署名・公証は未設定）。

## 機能

| 操作 | 内容 |
| --- | --- |
| 範囲撮影 | Control + Shift + Command + 4。Esc で中止 |
| ウィンドウ撮影 | Control + Shift + Command + 5。影なし |
| 全画面撮影 | メニューバーから。現在はメインディスプレイ |
| Quick Access Overlay | 画面左下に最大5枚までスタック表示。サムネイルから他アプリへ直接ドラッグ＆ドロップ、ダブルクリックで編集 |
| ピン留め (Pin) | 画像を最前面フローティングウィンドウで固定。スクロールで拡大縮小、Option+スクロールで透明度調整、右クリックで操作 |
| 注釈 | 選択/移動/削除 (`V`)、矢印 (`1`)、枠 (`2`)、ハイライト (`3`)、自動ナンバリング①②③ (`4`)、インライン文字入力 (`5`)、モザイク (`6`)、切り抜き (`7`) |
| スタイル仕上げ | 6色パレット＋カスタムカラー、線幅 S/M/L、CleanShot X 風グラデーション背景（Sunset / Ocean / Lavender / Mint / Midnight）・余白・角丸・影 |
| 編集・出力 | Command + Z / Shift + Command + Z で Undo / Redo。Command + C でコピー、Command + S で PNG 保存 |
| 録画 | Control + Shift + Command + 7 またはメニューバーから。3秒カウントダウン → 録画 → 専用パネルで停止・再生・保存（音声なし、MP4） |
| OCR | Control + Shift + Command + 6 で範囲指定。または Quick Access / ピン留め / エディタから実行 |
| 最近の撮影 | ローカルに直近20件の撮影履歴を保存し、メニューバー「最近の撮影」から再利用可能 |

録画は ScreenCaptureKit と AVAssetWriter を使用します。選択時は範囲外を暗くし、サイズと開始ボタンを表示。選び直し・カウントダウン中のキャンセルができます。録画中は赤い枠と経過時間・停止ボタンを表示し、選択内のアプリを操作できます。SnapLite の枠・パネル・ウィンドウはキャプチャ対象から除外します。

停止後に MP4 の映像トラックと長さを検証し、専用パネルから再生・保存・破棄できます。保存ダイアログをキャンセルしても録画は保持し、再度保存できます。保存成功後に Finder で表示します。録画エラー時には作業ファイルの場所を表示します。

範囲は 1 つのディスプレイ内で選択します。Retina の倍率を反映し、H.264 向けに出力寸法を偶数・長辺 4096px 以下に調整します。30fps 上限、カーソル表示あり、音声・カメラは収録しません。録画中の一時停止・範囲変更は未実装です。

## OCR 設定

- **Apple Vision（初期設定）**: 日本語・英語を Mac 内で認識。画像を送信しません。
- **Gemini API**: 設定でエンジンを切り替え、API キーとモデル ID を入力して保存。API キーは macOS Keychain に保存し、設定ファイル・ログには記録しません。
- Gemini 利用時だけ、OCR 対象の画像を Google の API へ送信します。料金・利用上限は利用する API 契約に依存します。
- 初期モデル ID は `gemini-2.5-flash`。利用可能な画像入力対応モデルへ変更できます。
- 注釈後の OCR では、書き出しと同じ合成済み画像を使用します。
- 認識結果は編集可能なウィンドウに表示し、ボタンでコピーできます。Gemini の結果は文字の補完・誤認識があり得るので確認してください。

## 構成

- `Sources/SnapLiteCore/`: UI 非依存のコアロジック・背景スタイル・履歴管理・OCR・録画データ処理・CLI 起動モード解析
- `Sources/SnapLite/`: AppKit ベースのメニューバー常駐アプリ・Quick Access Overlay・Pin Screenshot・注釈エディタ・画面録画・検証ハーネス
- `Tests/SnapLiteCoreTests/`: `SnapLiteCore` に対する単体テスト

## 検証

```sh
# 単体テストのみ
./scripts/test.sh

# テスト + デバッグビルド + 非破壊 UI/OCR 自己検証（verification/latest/ に report.json と PNG を出力）
./scripts/verify.sh

# 編集画面をサンプル画像で開く
open dist/SnapLite.app --args --demo
```

`./scripts/verify.sh` は合成サンプルだけを使って実動作確認を行い、既定では一般クリップボード・ユーザー設定・履歴・Keychain を変更しません（一般クリップボードも検証したい場合は `--touch-clipboard` を指定します）。なお、描画画像は AppKit のキャッシュ描画を使用しているため、一部の OS コントロールが写らないことがあります。実画面の見た目の完全な確認には `--demo` での起動も併用してください。

### 選択範囲録画の統合チェック

画面収録権限がすでに許可されている場合のみ実行できます。別プロセスの単色テスト画面を 2.5 秒録画し、出力サイズ・長さ・音声トラックなし・SnapLite の黄色いテストウィンドウの除外を検証します。

```sh
./scripts/verify.sh --with-recording
```

## 範囲・未検証事項

- スクロール撮影、録画編集、クラウド共有、注釈のリサイズハンドルは未実装。
- ショートカットは固定。ほかのアプリとの競合時はメニューバーから実行してください。
- 選択範囲録画は実機で 960×640・約 2.5 秒の MP4 生成、音声なし、SnapLite パネル除外まで検証済み。実マウスの一連操作、複数ディスプレイ実機、画面権限拒否からの復旧は追加の手動検証が必要です。
- Gemini への実通信と API キーの保存・再読込は、利用者のキーを設定して確認する必要があります。テストは外部 API を呼びません。
- モザイクは装飾的な画像処理で、秘密情報を確実に削除する機能ではありません。

参考: [CleanShot X](https://cleanshot.com/)、[Gemini 画像入力 API](https://ai.google.dev/gemini-api/docs/generate-content/image-understanding)、[Apple Vision](https://developer.apple.dev/documentation/vision/recognizing-text-in-images)
