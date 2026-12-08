import AppKit
import SnapLiteCore

final class SettingsController: NSWindowController {
    private let settings: OCRSettings
    private let secretStore: SecretStore
    let provider = NSPopUpButton()
    let model: NSTextField
    let key = NSSecureTextField()
    let feedback = NSTextField(labelWithString: "")

    init(
        settings: OCRSettings = OCRSettings(),
        secretStore: SecretStore = KeychainSecretStore()
    ) {
        self.settings = settings
        self.secretStore = secretStore
        self.model = NSTextField(string: settings.geminiModel)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 410),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)

        window.title = "SnapLite 設定"
        window.isReleasedWhenClosed = false

        provider.addItems(withTitles: [
            "Apple Vision — Mac内で認識",
            "Gemini API — Googleに画像を送信",
        ])
        provider.selectItem(at: settings.provider == .gemini ? 1 : 0)

        key.placeholderString = "変更するときだけ入力（Keychainに保存）"
        key.setAccessibilityLabel("Gemini APIキー")
        model.setAccessibilityLabel("GeminiモデルID")

        let note = NSTextField(
            wrappingLabelWithString: "Geminiを選ぶと、OCR実行時に対象画像をGoogleへ送信します。API利用料が発生する場合があります。Apple Visionはネットワークを使いません。"
        )
        note.textColor = .secondaryLabelColor
        note.font = .systemFont(ofSize: 12)

        let saveButton = actionButton("設定を保存", "checkmark", target: self, action: #selector(save))
        saveButton.keyEquivalent = "\r"
        let removeButton = actionButton("APIキーを削除", "trash", target: self, action: #selector(removeKey))
        let buttons = NSStackView(views: [removeButton, saveButton])
        buttons.spacing = 12

        let stack = NSStackView(views: [
            NSTextField(labelWithString: "OCRエンジン"),
            provider,
            NSTextField(labelWithString: "Gemini モデルID"),
            model,
            NSTextField(labelWithString: "APIキー"),
            key,
            note,
            buttons,
            feedback,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false

        let root = window.contentView!
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            model.widthAnchor.constraint(equalTo: stack.widthAnchor),
            key.widthAnchor.constraint(equalTo: stack.widthAnchor),
            note.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])

        window.center()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc func save() {
        do {
            let id = model.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard OCRSettings.isValidModelID(id) else {
                throw SnapLiteError(message: "モデルIDを確認してください")
            }
            let secret = key.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !secret.isEmpty {
                try secretStore.save(secret)
                key.stringValue = ""
            }
            let selectedProvider: OCRProvider = provider.indexOfSelectedItem == 1 ? .gemini : .appleVision
            if selectedProvider == .gemini, try secretStore.read() == nil {
                throw SnapLiteError(message: "Gemini APIキーを入力してください")
            }
            settings.geminiModel = id
            settings.provider = selectedProvider
            feedback.stringValue = "保存しました"
        } catch {
            feedback.stringValue = error.localizedDescription
        }
    }

    @objc func removeKey() {
        do {
            try secretStore.delete()
            key.stringValue = ""
            provider.selectItem(at: 0)
            settings.provider = .appleVision
            feedback.stringValue = "削除しました。Apple Visionに切り替えました"
        } catch {
            feedback.stringValue = error.localizedDescription
        }
    }
}
