# SnapLite

CleanShot Xの「撮る → 注釈 → コピー」を参考に、スクリーンショット・画面のみの録画・OCRに絞ったmacOSアプリの初期版。Swift / AppKit、外部ライブラリなし。既存のsoloplanerとはビルド・依存関係が独立したSwiftパッケージです。

## 起動

macOS 13以降、Xcode / Swift 5.9以降が必要です。

```sh
./scripts/build.sh
open dist/SnapLite.app
```

メニューバーの照準アイコンから操作します。初回の撮影・録画時にはmacOSの画面収録権限を許可してください。設定後にアプリの再起動が必要になる場合があります。ローカル利用向けのアドホック署名です。配布用のDeveloper ID署名・公証は未設定です。

## 機能

| 操作 | 内容 |
| --- | --- |
| 範囲撮影 | Control + Shift + Command + 4。Escで中止 |
| ウィンドウ撮影 | Control + Shift + Command + 5。影なし |
| 全画面撮影 | メニューバーから。現在はメインディスプレイ |
| 撮影後のプレビュー | 編集・OCR・コピー |
| 注釈 | 矢印、枠、文字、モザイク。1〜4でツール切替 |
| 編集 | Command + Z / Shift + Command + ZでUndo / Redo |
| 出力 | Command + Cで画像コピー、Command + SでPNG保存。元のピクセル寸法を維持 |
| 画像の読み込み | PNG / JPEG / TIFF / HEIC |
| 録画 | ドラッグで範囲指定 → 開始 → 3秒カウントダウン → 録画。専用パネルで停止・再生・保存。音声なし、MP4形式 |
| OCR | Control + Shift + Command + 6で範囲指定。またはプレビュー／エディタから実行 |

録画はScreenCaptureKitとAVAssetWriterを使用します。選択時は範囲外を暗くし、サイズと開始ボタンを表示。選び直し・カウントダウン中のキャンセルができます。録画中は赤い枠と経過時間・停止ボタンを表示し、選択内のアプリを操作できます。SnapLiteの枠・パネル・ウィンドウはキャプチャ対象から除外します。

停止後にMP4の映像トラックと長さを検証し、専用パネルから再生・保存・破棄できます。保存ダイアログをキャンセルしても録画は保持し、再度保存できます。保存成功後にFinderで表示します。録画エラー時には作業ファイルの場所を表示します。

範囲は1つのディスプレイ内で選択します。Retinaの倍率を反映し、H.264向けに出力寸法を偶数・長辺4096px以下に調整します。30fps上限、カーソル表示あり、音声・カメラは収録しません。録画中の一時停止・範囲変更は未実装です。

## OCR設定

- **Apple Vision（初期設定）**: 日本語・英語をMac内で認識。画像を送信しません。
- **Gemini API**: 設定でエンジンを切り替え、APIキーとモデルIDを入力して保存。APIキーはmacOS Keychainに保存し、設定ファイル・ログには記録しません。
- Gemini利用時だけ、OCR対象の画像をGoogleのAPIへ送信します。料金・利用上限は利用するAPI契約に依存します。
- 初期モデルIDは `gemini-2.5-flash`。利用可能な画像入力対応モデルへ変更できます。
- 注釈後のOCRでは、書き出しと同じ合成済み画像を使用します。
- 認識結果は編集可能なウィンドウに表示し、ボタンでコピーできます。Geminiの結果は文字の補完・誤認識があり得るので確認してください。

## 検証

```sh
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache" \
SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/module-cache" \
swift test --disable-sandbox

# 合成サンプルだけを使う実動作確認。クリップボードをサンプル画像で置き換えます。
dist/SnapLite.app/Contents/MacOS/SnapLite --self-check "$PWD/verification"

# 編集画面をサンプル画像で開く
open dist/SnapLite.app --args --demo
```

自動テストは出力寸法・Undo/Redo・モザイク範囲・Geminiリクエストとエラー処理を確認します。self-checkはApple Visionでの実認識、PNG出力、画像クリップボードの読み戻し、ウィンドウの描画、録画の範囲指定・カウントダウン・キャンセルを確認します（実録画は行いません）。描画画像はAppKitのキャッシュ描画で、一部のOSコントロールが写らないことがあります。実画面の見た目の完全な確認には使えません。

## 初期版の範囲・未検証事項

- スクロール撮影、録画編集、クラウド共有、履歴、ピン留め、注釈の配置後移動、切り抜きは未実装。
- ショートカットは固定。ほかのアプリとの競合時はメニューバーから実行してください。
- 選択範囲録画は実機で960×640・約2.5秒のMP4生成、音声なし、SnapLiteパネル除外まで検証済み。範囲選択・カウントダウン・キャンセルもアプリ内チェックで確認しています。実マウスの一連操作、複数ディスプレイ実機、画面権限拒否からの復旧は追加の手動検証が必要です。
- Geminiへの実通信とAPIキーの保存・再読込は、利用者のキーを設定して確認する必要があります。テストは外部APIを呼びません。
- モザイクは装飾的な画像処理で、秘密情報を確実に削除する機能ではありません。

参考: [CleanShot X](https://cleanshot.com/)、[Gemini画像入力API](https://ai.google.dev/gemini-api/docs/generate-content/image-understanding)、[Apple Vision](https://developer.apple.com/documentation/vision/recognizing-text-in-images)

### 選択範囲録画の統合チェック

画面収録権限がすでに許可されている場合のみ実行します。別プロセスの単色テスト画面を2.5秒録画し、出力サイズ・長さ・音声トラックなし・SnapLiteの黄色いテストウィンドウの除外を検証します。権限がない場合は録画せず終了します。

```sh
dist/SnapLite.app/Contents/MacOS/SnapLite --recording-check "$PWD/verification/recording"
```
