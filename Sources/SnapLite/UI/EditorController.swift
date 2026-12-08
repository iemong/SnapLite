import AppKit
import SnapLiteCore
import UniformTypeIdentifiers

final class EditorController: NSWindowController, NSWindowDelegate {
    let captureDocument: CaptureDocument
    let canvas: CanvasView
    var undoButton: NSButton!
    var redoButton: NSButton!
    var status: NSTextField!
    var copyButton: NSButton!
    var tools: NSSegmentedControl!
    var onClose: (() -> Void)?
    var onOCR: (() -> Void)?

    init(document: CaptureDocument) {
        self.captureDocument = document
        self.canvas = CanvasView(document: document)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 680),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)

        window.title = "SnapLite — 注釈"
        window.minSize = NSSize(width: 790, height: 420)
        window.isReleasedWhenClosed = false
        window.delegate = self

        let root = NSView()
        window.contentView = root

        tools = NSSegmentedControl(
            labels: Tool.allCases.map(\.title),
            trackingMode: .selectOne,
            target: self,
            action: #selector(toolChanged)
        )
        tools.selectedSegment = 0
        for tool in Tool.allCases {
            tools.setImage(
                NSImage(systemSymbolName: tool.symbol, accessibilityDescription: tool.title),
                forSegment: tool.rawValue
            )
            tools.setToolTip("\(tool.title)（\(tool.rawValue + 1)）", forSegment: tool.rawValue)
        }

        let color = NSColorWell()
        color.color = .systemRed
        color.target = self
        color.action = #selector(colorChanged)
        color.setAccessibilityLabel("注釈の色")
        color.translatesAutoresizingMaskIntoConstraints = false
        color.widthAnchor.constraint(equalToConstant: 40).isActive = true

        undoButton = actionButton("", "arrow.uturn.backward", target: self, action: #selector(undoMark))
        undoButton.toolTip = "取り消す ⌘Z"
        undoButton.setAccessibilityLabel("取り消す")

        redoButton = actionButton("", "arrow.uturn.forward", target: self, action: #selector(redoMark))
        redoButton.toolTip = "やり直す ⇧⌘Z"
        redoButton.setAccessibilityLabel("やり直す")

        let save = actionButton("保存", "square.and.arrow.down", target: self, action: #selector(saveImage))
        save.keyEquivalent = "s"

        copyButton = actionButton("コピー", "doc.on.doc", target: self, action: #selector(copyImageAction))
        copyButton.keyEquivalent = "c"
        copyButton.bezelColor = .controlAccentColor

        let ocr = actionButton("OCR", "text.viewfinder", target: self, action: #selector(runOCR))

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let bar = NSStackView(views: [tools, color, undoButton, redoButton, spacer, ocr, save, copyButton])
        bar.spacing = 10
        bar.orientation = .horizontal

        status = NSTextField(labelWithString: "")
        status.font = .systemFont(ofSize: 11)
        status.textColor = .secondaryLabelColor

        let hint = NSTextField(labelWithString: "1–4 ツール切替    ·    ⌘Z 取り消す    ·    ⌘C コピー")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor

        for view in [bar, canvas, status!, hint] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }

        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            bar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            bar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            bar.heightAnchor.constraint(equalToConstant: 34),

            canvas.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 12),
            canvas.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            canvas.bottomAnchor.constraint(equalTo: status.topAnchor, constant: -8),

            status.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            status.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -10),

            hint.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            hint.centerYAnchor.constraint(equalTo: status.centerYAnchor),
        ])

        canvas.changed = { [weak self] in self?.refresh() }
        refresh()
        window.center()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func refresh() {
        undoButton.isEnabled = captureDocument.canUndo
        redoButton.isEnabled = captureDocument.canRedo
        status.stringValue = "\(captureDocument.image.width) × \(captureDocument.image.height) px  ·  注釈 \(captureDocument.marks.count)"
        canvas.needsDisplay = true
    }

    @objc func runOCR() {
        onOCR?()
    }

    @objc func toolChanged() {
        canvas.tool = Tool(rawValue: tools.selectedSegment) ?? .arrow
        window?.makeFirstResponder(canvas)
    }

    @objc func colorChanged(_ sender: NSColorWell) {
        canvas.ink = sender.color
    }

    @objc func undoMark() {
        captureDocument.undo()
        refresh()
    }

    @objc func redoMark() {
        captureDocument.redo()
        refresh()
    }

    @objc func copyImageAction() {
        _ = copyImage(to: .general)
    }

    @discardableResult
    func copyImage(to pasteboard: NSPasteboard = .general) -> Bool {
        guard let image = captureDocument.rendered() else {
            showError("画像を作成できませんでした")
            return false
        }
        pasteboard.clearContents()
        if pasteboard.writeObjects([NSImage(cgImage: image, size: captureDocument.size)]) {
            status.stringValue = "コピーしました — ⌘V で貼り付け"
            return true
        } else {
            showError("コピーできませんでした")
            return false
        }
    }

    @objc func saveImage() {
        guard let window else {
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "SnapLite-\(Int(Date().timeIntervalSince1970)).png"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let self, let url = panel.url else {
                return
            }
            do {
                guard let data = self.captureDocument.png() else {
                    throw CocoaError(.fileWriteUnknown)
                }
                try data.write(to: url, options: .atomic)
                self.status.stringValue = "保存しました — \(url.lastPathComponent)"
            } catch {
                showError("保存できませんでした", detail: error.localizedDescription)
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }
}
