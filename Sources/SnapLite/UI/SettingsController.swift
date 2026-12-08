import AppKit
import SnapLiteCore

final class SettingsController: NSWindowController {
    private let aiSettings: AISettings
    private let secretStoreProvider: (AIProviderKind) -> SecretStore

    let providerPopup = NSPopUpButton()
    let endpointField = NSTextField()
    let modelField = NSTextField()
    let keyField = NSSecureTextField()
    let feedbackLabel = NSTextField(labelWithString: "")

    init(
        aiSettings: AISettings = AISettings(),
        secretStoreProvider: @escaping (AIProviderKind) -> SecretStore = { KeychainSecretStore.forProvider($0) }
    ) {
        self.aiSettings = aiSettings
        self.secretStoreProvider = secretStoreProvider

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 500),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)

        window.title = "SnapLite AI / OCR 設定"
        window.isReleasedWhenClosed = false

        providerPopup.addItems(withTitles: AIProviderKind.allCases.map(\.displayName))
        if let index = AIProviderKind.allCases.firstIndex(of: aiSettings.provider) {
            providerPopup.selectItem(at: index)
        }
        providerPopup.target = self
        providerPopup.action = #selector(providerChanged)

        endpointField.stringValue = aiSettings.endpointURL
        endpointField.placeholderString = "例: http://localhost:11434/v1"
        endpointField.setAccessibilityLabel("AIエンドポイントURL")

        modelField.stringValue = aiSettings.model
        modelField.placeholderString = "例: gemma3:4b / claude-sonnet-4-20250514"
        modelField.setAccessibilityLabel("AIモデルID")

        keyField.placeholderString = "変更するときだけ入力（Keychainに保存 · Local LLM時は空可）"
        keyField.setAccessibilityLabel("APIキー")

        let note = NSTextField(
            wrappingLabelWithString: "SnapLite にクラウド共有機能はありません。ローカルのみ／Ollama 選択時は画像が外部へ送信されません。Claude / OpenAI / Gemini 選択時は、OCR・AI指示書・AI注釈の実行時のみ対象画像を送信します。"
        )
        note.textColor = .secondaryLabelColor
        note.font = .systemFont(ofSize: 12)

        let saveButton = actionButton("設定を保存", "checkmark", target: self, action: #selector(save))
        saveButton.keyEquivalent = "\r"
        let removeButton = actionButton("APIキーを削除", "trash", target: self, action: #selector(removeKey))
        let buttons = NSStackView(views: [removeButton, saveButton])
        buttons.spacing = 12

        let stack = NSStackView(views: [
            NSTextField(labelWithString: "AI / OCR エンジン"),
            providerPopup,
            NSTextField(labelWithString: "エンドポイント URL（Ollama / LM Studio / 互換 API 用）"),
            endpointField,
            NSTextField(labelWithString: "モデル ID"),
            modelField,
            NSTextField(labelWithString: "API キー（BYOK · macOS Keychain に保存）"),
            keyField,
            note,
            buttons,
            feedbackLabel,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false

        let root = window.contentView!
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 20),
            endpointField.widthAnchor.constraint(equalTo: stack.widthAnchor),
            modelField.widthAnchor.constraint(equalTo: stack.widthAnchor),
            keyField.widthAnchor.constraint(equalTo: stack.widthAnchor),
            note.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])

        applyFieldEnablement(for: aiSettings.provider)
        window.center()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var selectedProvider: AIProviderKind {
        let index = providerPopup.indexOfSelectedItem
        guard AIProviderKind.allCases.indices.contains(index) else {
            return .localOnly
        }
        return AIProviderKind.allCases[index]
    }

    @objc private func providerChanged() {
        let provider = selectedProvider
        endpointField.stringValue = provider.defaultEndpointURL
        modelField.stringValue = provider.defaultModel
        applyFieldEnablement(for: provider)
        feedbackLabel.stringValue = ""
    }

    private func applyFieldEnablement(for provider: AIProviderKind) {
        let usesEngine = (provider != .localOnly)
        endpointField.isEnabled = usesEngine
        modelField.isEnabled = usesEngine
        keyField.isEnabled = usesEngine
    }

    @objc func save() {
        do {
            let provider = selectedProvider
            let endpoint = endpointField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let modelID = modelField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            let store = secretStoreProvider(provider)

            if provider != .localOnly {
                guard AISettings.isValidModelID(modelID) else {
                    throw SnapLiteError(message: "モデルIDを確認してください")
                }
                let secret = keyField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
                if !secret.isEmpty {
                    try store.save(secret)
                    keyField.stringValue = ""
                }
                if provider.requiresAPIKey, (try store.read() ?? "").isEmpty {
                    throw SnapLiteError(message: "\(provider.displayName) の API キーを入力してください")
                }
                let testConfig = AIConfiguration(
                    provider: provider,
                    endpointURL: endpoint.isEmpty ? provider.defaultEndpointURL : endpoint,
                    model: modelID
                )
                let storedKey = (try store.read()) ?? ""
                _ = try AIClient.makeOCRRequest(png: Data([1]), config: testConfig, apiKey: storedKey)
            }

            aiSettings.update(
                provider: provider,
                endpointURL: endpoint.isEmpty ? provider.defaultEndpointURL : endpoint,
                model: modelID.isEmpty ? provider.defaultModel : modelID
            )
            feedbackLabel.stringValue = "保存しました（\(provider.displayName)）"
        } catch {
            feedbackLabel.stringValue = error.localizedDescription
        }
    }

    @objc func removeKey() {
        do {
            let provider = selectedProvider
            try secretStoreProvider(provider).delete()
            keyField.stringValue = ""
            if provider.requiresAPIKey {
                providerPopup.selectItem(at: 0)
                providerChanged()
                aiSettings.provider = .localOnly
                feedbackLabel.stringValue = "キーを削除し、ローカルのみモードに切り替えました"
            } else {
                feedbackLabel.stringValue = "保存済みの API キーを削除しました"
            }
        } catch {
            feedbackLabel.stringValue = error.localizedDescription
        }
    }
}
