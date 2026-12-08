import AppKit
import SnapLiteCore
import UniformTypeIdentifiers

private final class SwatchButton: NSButton {
    let swatchColor: NSColor
    var isSelectedSwatch = false {
        didSet { needsDisplay = true }
    }

    init(color: NSColor, name: String, target: AnyObject, action: Selector) {
        self.swatchColor = color
        super.init(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
        self.target = target
        self.action = action
        self.title = ""
        self.isBordered = false
        self.toolTip = name
        self.setAccessibilityLabel("色: \(name)")
        translatesAutoresizingMaskIntoConstraints = false
        widthAnchor.constraint(equalToConstant: 20).isActive = true
        heightAnchor.constraint(equalToConstant: 20).isActive = true
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        let dotRect = bounds.insetBy(dx: 3, dy: 3)
        swatchColor.setFill()
        NSBezierPath(ovalIn: dotRect).fill()

        if isSelectedSwatch {
            NSColor.controlAccentColor.setStroke()
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1))
            ring.lineWidth = 2
            ring.stroke()
        } else {
            NSColor.white.withAlphaComponent(0.35).setStroke()
            let ring = NSBezierPath(ovalIn: dotRect)
            ring.lineWidth = 1
            ring.stroke()
        }
    }
}

final class EditorController: NSWindowController, NSWindowDelegate {
    let captureDocument: CaptureDocument
    let canvas: CanvasView
    var tools: NSSegmentedControl!
    var strokeWidths: NSSegmentedControl!
    var colorWell: NSColorWell!
    private var swatches: [SwatchButton] = []

    var undoButton: NSButton!
    var redoButton: NSButton!
    var deleteButton: NSButton!
    var copyButton: NSButton!

    var backgroundPresets: NSSegmentedControl!
    var paddingPresets: NSSegmentedControl!
    var roundedCheckbox: NSButton!
    var resetCropButton: NSButton!

    var status: NSTextField!

    var onClose: (() -> Void)?
    var onOCR: (() -> Void)?
    var onPin: ((CaptureDocument) -> Void)?

    init(document: CaptureDocument) {
        self.captureDocument = document
        self.canvas = CanvasView(document: document)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1120, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)

        window.title = "SnapLite — 注釈"
        window.minSize = NSSize(width: 980, height: 540)
        window.isReleasedWhenClosed = false
        window.delegate = self

        let root = NSView()
        window.contentView = root

        // Top toolbar
        tools = NSSegmentedControl(
            labels: Tool.allCases.map { _ in "" },
            trackingMode: .selectOne,
            target: self,
            action: #selector(toolChanged)
        )
        tools.selectedSegment = Tool.arrow.rawValue
        for tool in Tool.allCases {
            tools.setImage(
                NSImage(systemSymbolName: tool.symbol, accessibilityDescription: tool.title),
                forSegment: tool.rawValue
            )
            tools.setWidth(34, forSegment: tool.rawValue)
            tools.setToolTip("\(tool.title)（\(tool.shortcutLabel)）", forSegment: tool.rawValue)
        }

        swatches = ColorPalette.swatches.map { swatch in
            SwatchButton(
                color: swatch.color,
                name: swatch.name,
                target: self,
                action: #selector(swatchClicked(_:))
            )
        }
        swatches.first?.isSelectedSwatch = true
        let swatchStack = NSStackView(views: swatches)
        swatchStack.orientation = .horizontal
        swatchStack.spacing = 4

        colorWell = NSColorWell()
        colorWell.color = ColorPalette.swatches[0].color
        colorWell.target = self
        colorWell.action = #selector(colorChanged)
        colorWell.setAccessibilityLabel("カスタムカラー")
        colorWell.translatesAutoresizingMaskIntoConstraints = false
        colorWell.widthAnchor.constraint(equalToConstant: 34).isActive = true

        strokeWidths = NSSegmentedControl(
            labels: StrokeWidthPreset.allCases.map(\.title),
            trackingMode: .selectOne,
            target: self,
            action: #selector(strokeWidthChanged)
        )
        strokeWidths.selectedSegment = StrokeWidthPreset.medium.rawValue
        for preset in StrokeWidthPreset.allCases {
            strokeWidths.setWidth(30, forSegment: preset.rawValue)
        }
        strokeWidths.toolTip = "線の太さ (S / M / L)"

        undoButton = actionButton("", "arrow.uturn.backward", target: self, action: #selector(undoMark))
        undoButton.toolTip = "取り消す ⌘Z"
        undoButton.setAccessibilityLabel("取り消す")

        redoButton = actionButton("", "arrow.uturn.forward", target: self, action: #selector(redoMark))
        redoButton.toolTip = "やり直す ⇧⌘Z"
        redoButton.setAccessibilityLabel("やり直す")

        deleteButton = actionButton("", "trash", target: self, action: #selector(deleteSelected))
        deleteButton.toolTip = "選択中の注釈を削除 (Delete)"
        deleteButton.setAccessibilityLabel("選択中の注釈を削除")

        let pin = actionButton("ピン", "pin", target: self, action: #selector(pinImage))
        pin.toolTip = "画面最前面にピン留め"

        let ocr = actionButton("OCR", "text.viewfinder", target: self, action: #selector(runOCR))

        let save = actionButton("保存", "square.and.arrow.down", target: self, action: #selector(saveImage))
        save.keyEquivalent = "s"

        copyButton = actionButton("コピー", "doc.on.doc", target: self, action: #selector(copyImageAction))
        copyButton.keyEquivalent = "c"
        copyButton.bezelColor = .controlAccentColor

        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let topBar = NSStackView(views: [
            tools,
            swatchStack,
            colorWell,
            strokeWidths,
            undoButton,
            redoButton,
            deleteButton,
            spacer,
            pin,
            ocr,
            save,
            copyButton,
        ])
        topBar.spacing = 8
        topBar.orientation = .horizontal
        topBar.alignment = .centerY

        // Bottom background & crop bar
        let bgLabel = NSTextField(labelWithString: "背景")
        bgLabel.font = .systemFont(ofSize: 11, weight: .medium)
        bgLabel.textColor = .secondaryLabelColor

        backgroundPresets = NSSegmentedControl(
            labels: BackgroundStyle.Preset.allCases.map(\.title),
            trackingMode: .selectOne,
            target: self,
            action: #selector(backgroundChanged)
        )
        backgroundPresets.selectedSegment = 0

        let padLabel = NSTextField(labelWithString: "余白")
        padLabel.font = .systemFont(ofSize: 11, weight: .medium)
        padLabel.textColor = .secondaryLabelColor

        paddingPresets = NSSegmentedControl(
            labels: BackgroundStyle.PaddingPreset.allCases.map(\.title),
            trackingMode: .selectOne,
            target: self,
            action: #selector(backgroundChanged)
        )
        paddingPresets.selectedSegment = 1

        roundedCheckbox = NSButton(
            checkboxWithTitle: "角丸",
            target: self,
            action: #selector(backgroundChanged)
        )
        roundedCheckbox.state = .on

        resetCropButton = actionButton("切り抜き解除", "arrow.uturn.backward.circle", target: self, action: #selector(resetCrop))
        resetCropButton.controlSize = .small

        let bgSpacer = NSView()
        bgSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let styleBar = NSStackView(views: [
            bgLabel,
            backgroundPresets,
            padLabel,
            paddingPresets,
            roundedCheckbox,
            bgSpacer,
            resetCropButton,
        ])
        styleBar.orientation = .horizontal
        styleBar.alignment = .centerY
        styleBar.spacing = 10

        status = NSTextField(labelWithString: "")
        status.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        status.textColor = .secondaryLabelColor

        let hint = NSTextField(
            labelWithString: "V 選択  ·  1–7 ツール  ·  Del 削除  ·  ⌘Z 戻す  ·  ⌘C コピー"
        )
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor

        for view in [topBar, canvas, styleBar, status!, hint] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }

        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            topBar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            topBar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            topBar.heightAnchor.constraint(equalToConstant: 34),

            canvas.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 10),
            canvas.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            canvas.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            canvas.bottomAnchor.constraint(equalTo: styleBar.topAnchor, constant: -10),

            styleBar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            styleBar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            styleBar.bottomAnchor.constraint(equalTo: status.topAnchor, constant: -8),
            styleBar.heightAnchor.constraint(equalToConstant: 28),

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
        deleteButton.isEnabled = canvas.selectedMarkID != nil

        let bg = captureDocument.background
        if let presetIdx = BackgroundStyle.Preset.allCases.firstIndex(of: bg.preset) {
            backgroundPresets.selectedSegment = presetIdx
        }
        if let padIdx = BackgroundStyle.PaddingPreset.allCases.firstIndex(where: { $0.rawValue == bg.padding }) {
            paddingPresets.selectedSegment = padIdx
        }
        paddingPresets.isEnabled = bg.isEnabled
        roundedCheckbox.isEnabled = bg.isEnabled
        roundedCheckbox.state = bg.cornerRadius > 0 ? .on : .off
        resetCropButton.isEnabled = captureDocument.cropRect != nil

        let outW = Int(round(captureDocument.outputSize.width))
        let outH = Int(round(captureDocument.outputSize.height))
        var summary = "\(outW) × \(outH) px  ·  注釈 \(captureDocument.marks.count)"
        if captureDocument.cropRect != nil {
            summary += "  ·  切り抜き中"
        }
        if bg.isEnabled {
            summary += "  ·  背景 \(bg.preset.title)"
        }
        status.stringValue = summary
        canvas.needsDisplay = true
    }

    func selectTool(_ tool: Tool) {
        tools.selectedSegment = tool.rawValue
        toolChanged()
    }

    @objc func runOCR() {
        canvas.commitInlineTextIfNeeded()
        onOCR?()
    }

    @objc func pinImage() {
        canvas.commitInlineTextIfNeeded()
        onPin?(captureDocument)
    }

    @objc func toolChanged() {
        canvas.tool = Tool(rawValue: tools.selectedSegment) ?? .arrow
        window?.makeFirstResponder(canvas)
        refresh()
    }

    @objc private func swatchClicked(_ sender: SwatchButton) {
        swatches.forEach { $0.isSelectedSwatch = ($0 === sender) }
        colorWell.color = sender.swatchColor
        canvas.ink = sender.swatchColor
    }

    @objc func colorChanged(_ sender: NSColorWell) {
        swatches.forEach { $0.isSelectedSwatch = false }
        canvas.ink = sender.color
    }

    @objc func strokeWidthChanged() {
        let preset = StrokeWidthPreset(rawValue: strokeWidths.selectedSegment) ?? .medium
        canvas.strokeWidth = preset.width
    }

    @objc func backgroundChanged() {
        let preset = BackgroundStyle.Preset.allCases[safe: backgroundPresets.selectedSegment] ?? .none
        let padding = BackgroundStyle.PaddingPreset.allCases[safe: paddingPresets.selectedSegment]?.rawValue ?? 64
        let cornerRadius: CGFloat = roundedCheckbox.state == .on ? 16 : 0
        captureDocument.setBackground(
            BackgroundStyle(
                preset: preset,
                padding: padding,
                cornerRadius: cornerRadius,
                shadowEnabled: true
            )
        )
        refresh()
    }

    @objc func resetCrop() {
        captureDocument.setCrop(nil)
        refresh()
    }

    @objc func deleteSelected() {
        _ = canvas.deleteSelectedMark()
    }

    @objc func undoMark() {
        captureDocument.undo()
        canvas.selectedMarkID = nil
        refresh()
    }

    @objc func redoMark() {
        captureDocument.redo()
        canvas.selectedMarkID = nil
        refresh()
    }

    @objc func copyImageAction() {
        canvas.commitInlineTextIfNeeded()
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
            canvas.showToast("クリップボードにコピーしました")
            return true
        } else {
            showError("コピーできませんでした")
            return false
        }
    }

    @objc func saveImage() {
        canvas.commitInlineTextIfNeeded()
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
                self.canvas.showToast("保存しました")
            } catch {
                showError("保存できませんでした", detail: error.localizedDescription)
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        onClose?()
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
