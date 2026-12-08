import AppKit

final class WelcomeWindowController {
    private(set) var window: NSWindow?

    var onCaptureRegion: (() -> Void)?
    var onStartRecording: (() -> Void)?
    var onCaptureOCR: (() -> Void)?
    var onImportImage: (() -> Void)?
    var onShowSettings: (() -> Void)?

    func show() {
        if let window {
            NSApp.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 490, height: 440),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "SnapLite"
        window.isReleasedWhenClosed = false

        let title = NSTextField(labelWithString: "撮る。伝える。AIに繋ぐ。")
        title.font = .systemFont(ofSize: 25, weight: .bold)

        let subtitle = NSTextField(
            wrappingLabelWithString: "D&D・ピン留め・音声での指示書作成・Local LLM / BYOK・同梱 CLI (snaplite) までローカル完結。"
        )
        subtitle.textColor = .secondaryLabelColor

        let capture = actionButton("範囲を撮影    ⌃⇧⌘4", "viewfinder", target: self, action: #selector(captureRegionAction))
        let record = actionButton("画面を録画    ⌃⇧⌘7", "record.circle", target: self, action: #selector(startRecordingAction))
        let ocr = actionButton("範囲から文字を認識    ⌃⇧⌘6", "text.viewfinder", target: self, action: #selector(captureOCRAction))
        let open = actionButton("画像を開いて注釈・音声指示書を試す", "photo", target: self, action: #selector(importImageAction))
        let preferences = actionButton("AI / OCR 設定（Ollama・Claude・OpenAI・Gemini）", "gearshape", target: self, action: #selector(showSettingsAction))

        let note = NSTextField(
            wrappingLabelWithString: "クラウドアップロード機能はありません。撮影・音声入力時は macOS の画面収録・マイク・音声認識の許可を設定してください。"
        )
        note.font = .systemFont(ofSize: 11)
        note.textColor = .secondaryLabelColor

        let stack = NSStackView(views: [title, subtitle, capture, record, ocr, open, preferences, note])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.translatesAutoresizingMaskIntoConstraints = false

        let root = window.contentView!
        root.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 24),
            stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 28),
            stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -28),
        ])

        self.window = window
        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.close()
    }

    @objc private func captureRegionAction() {
        onCaptureRegion?()
    }

    @objc private func startRecordingAction() {
        onStartRecording?()
    }

    @objc private func captureOCRAction() {
        onCaptureOCR?()
    }

    @objc private func importImageAction() {
        onImportImage?()
    }

    @objc private func showSettingsAction() {
        onShowSettings?()
    }
}
