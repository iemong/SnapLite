import AppKit

final class OCRResultWindowController {
    private(set) var window: NSWindow?
    private var textView: NSTextView?
    private var copyButton: NSButton?

    func showLoading(remote: Bool) {
        ensureWindow()
        guard let window, let textView, let copyButton else {
            return
        }
        window.title = remote ? "OCR — Geminiに送信して認識中…" : "OCR — Mac内で認識中…"
        copyButton.isEnabled = false
        copyButton.title = "テキストをコピー"
        textView.string = "文字を認識しています…\n結果はここで編集し、⌘A → ⌘C でコピーできます。"

        window.center()
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func showResult(_ text: String, remote: Bool) {
        ensureWindow()
        guard let window, let textView, let copyButton else {
            return
        }
        copyButton.isEnabled = !text.isEmpty
        copyButton.title = "テキストをコピー"
        textView.string = text.isEmpty ? "文字が見つかりませんでした。" : text
        window.title = remote
            ? "OCR — Gemini · 結果を確認してコピー"
            : "OCR — Apple Vision · 結果を確認してコピー"
    }

    func showError(_ message: String) {
        ensureWindow()
        guard let window, let textView, let copyButton else {
            return
        }
        copyButton.isEnabled = false
        textView.string = message
        window.title = "OCR — 認識できませんでした"
    }

    func bringToFront() {
        window?.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.close()
    }

    private func ensureWindow() {
        if let window {
            window.orderFront(nil)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 430),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true

        let copy = actionButton("テキストをコピー", "doc.on.doc", target: self, action: #selector(copyResult))
        copy.isEnabled = false

        let root = window.contentView!
        for view in [scroll, copy] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: root.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: copy.topAnchor, constant: -12),

            copy.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            copy.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
        ])

        root.layoutSubtreeIfNeeded()

        let text = NSTextView(frame: scroll.bounds)
        text.isEditable = true
        text.isRichText = false
        text.font = .systemFont(ofSize: 15)
        text.textContainerInset = NSSize(width: 20, height: 20)
        text.autoresizingMask = [.width]
        text.isVerticallyResizable = true
        text.textContainer?.widthTracksTextView = true
        scroll.documentView = text

        window.center()
        self.window = window
        self.textView = text
        self.copyButton = copy
    }

    @objc private func copyResult(_ sender: NSButton) {
        guard let textView, !textView.string.isEmpty else {
            return
        }
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(textView.string, forType: .string) {
            sender.title = "コピーしました"
        }
    }
}
