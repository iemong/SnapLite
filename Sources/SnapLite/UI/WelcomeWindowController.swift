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
            contentRect: NSRect(x: 0, y: 0, width: 470, height: 430),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "SnapLite"
        window.isReleasedWhenClosed = false

        let title = NSTextField(labelWithString: "撮る。伝える。読み取る。")
        title.font = .systemFont(ofSize: 25, weight: .bold)

        let subtitle = NSTextField(
            wrappingLabelWithString: "クイックオーバーレイからのD&D、ピン留め、注釈・背景仕上げ、OCRまで。\n必要な操作を、メニューバーからすぐに。"
        )
        subtitle.textColor = .secondaryLabelColor

        let capture = actionButton("範囲を撮影    ⌃⇧⌘4", "viewfinder", target: self, action: #selector(captureRegionAction))
        let record = actionButton("画面を録画    ⌃⇧⌘7", "record.circle", target: self, action: #selector(startRecordingAction))
        let ocr = actionButton("範囲から文字を認識    ⌃⇧⌘6", "text.viewfinder", target: self, action: #selector(captureOCRAction))
        let open = actionButton("画像を開いて試す", "photo", target: self, action: #selector(importImageAction))
        let preferences = actionButton("OCRの設定", "gearshape", target: self, action: #selector(showSettingsAction))

        let note = NSTextField(
            wrappingLabelWithString: "撮影時に必要な画面収録の許可は、macOSの案内に従って設定してください。"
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
