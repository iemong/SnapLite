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
    let instructionPanel = InstructionPanelView(frame: .zero)
    private let aiSettings: AISettings
    private var instructionPanelWidthConstraint: NSLayoutConstraint!
    private var aiTask: Task<Void, Never>?

    var tools: NSSegmentedControl!
    var strokeWidths: NSSegmentedControl!
    var colorWell: NSColorWell!
    private var swatches: [SwatchButton] = []

    var undoButton: NSButton!
    var redoButton: NSButton!
    var deleteButton: NSButton!
    var instructionButton: NSButton!
    var copyButton: NSButton!

    var backgroundPresets: NSSegmentedControl!
    var paddingPresets: NSSegmentedControl!
    var roundedCheckbox: NSButton!
    var resetCropButton: NSButton!

    var status: NSTextField!

    var onClose: (() -> Void)?
    var onOCR: (() -> Void)?
    var onPin: ((CaptureDocument) -> Void)?
    var onOpenSettings: (() -> Void)?

    private(set) var isInstructionPanelVisible = false

    init(document: CaptureDocument, aiSettings: AISettings = AISettings()) {
        self.captureDocument = document
        self.aiSettings = aiSettings
        self.canvas = CanvasView(document: document)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1140, height: 760),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        super.init(window: window)

        window.title = "SnapLite — 注釈"
        window.minSize = NSSize(width: 1020, height: 540)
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
            tools.setWidth(32, forSegment: tool.rawValue)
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
        colorWell.widthAnchor.constraint(equalToConstant: 32).isActive = true

        strokeWidths = NSSegmentedControl(
            labels: StrokeWidthPreset.allCases.map(\.title),
            trackingMode: .selectOne,
            target: self,
            action: #selector(strokeWidthChanged)
        )
        strokeWidths.selectedSegment = StrokeWidthPreset.medium.rawValue
        for preset in StrokeWidthPreset.allCases {
            strokeWidths.setWidth(28, forSegment: preset.rawValue)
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

        instructionButton = actionButton("指示書", "mic.badge.plus", target: self, action: #selector(toggleInstructionPanel))
        instructionButton.toolTip = "音声・AI 指示書パネルを開く (I)"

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
            instructionButton,
            pin,
            ocr,
            save,
            copyButton,
        ])
        topBar.spacing = 6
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
            labelWithString: "V 選択  ·  1–7 ツール  ·  I 指示書  ·  Del 削除  ·  ⌘Z 戻す  ·  ⌘C コピー"
        )
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor

        instructionPanel.isHidden = true
        instructionPanelWidthConstraint = instructionPanel.widthAnchor.constraint(equalToConstant: 0)

        for view in [topBar, canvas, instructionPanel, styleBar, status!, hint] {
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
            canvas.trailingAnchor.constraint(equalTo: instructionPanel.leadingAnchor),
            canvas.bottomAnchor.constraint(equalTo: styleBar.topAnchor, constant: -10),

            instructionPanel.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 10),
            instructionPanel.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            instructionPanel.bottomAnchor.constraint(equalTo: styleBar.topAnchor, constant: -10),
            instructionPanelWidthConstraint,

            styleBar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            styleBar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            styleBar.bottomAnchor.constraint(equalTo: status.topAnchor, constant: -8),
            styleBar.heightAnchor.constraint(equalToConstant: 28),

            status.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            status.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -10),

            hint.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            hint.centerYAnchor.constraint(equalTo: status.centerYAnchor),
        ])

        configureInstructionPanelCallbacks()
        canvas.changed = { [weak self] in self?.refresh() }
        refresh()
        window.center()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func configureInstructionPanelCallbacks() {
        instructionPanel.onFormatBrief = { [weak self] rawNote in
            self?.formatInstructionBrief(rawNote)
        }
        instructionPanel.onAnnotateWithAI = { [weak self] instruction in
            self?.annotateWithAI(instruction)
        }
        instructionPanel.onCopyMarkdown = { [weak self] markdown in
            self?.copyMarkdown(markdown)
        }
        instructionPanel.onSaveWithMarkdown = { [weak self] markdown in
            self?.saveImageWithMarkdown(markdown)
        }
    }

    func setInstructionPanelVisible(_ visible: Bool) {
        isInstructionPanelVisible = visible
        instructionPanel.isHidden = !visible
        instructionPanelWidthConstraint.constant = visible ? 320 : 0
        instructionButton.bezelColor = visible ? .controlAccentColor : nil
        if !visible {
            instructionPanel.stopSpeechIfRunning()
        }
    }

    @objc func toggleInstructionPanel() {
        setInstructionPanelVisible(!isInstructionPanelVisible)
    }

    func formatInstructionBrief(_ rawNote: String) {
        let config = aiSettings.configuration
        if config.provider == .localOnly {
            let ocrText = try? OCRService.local(captureDocument.image)
            let formatted = InstructionBriefFormatter.format(
                imageFilename: nil,
                imageSize: captureDocument.outputSize,
                note: rawNote,
                marks: captureDocument.marks,
                ocrText: ocrText
            )
            instructionPanel.text = formatted
            instructionPanel.setStatus("ローカルで指示書を整形しました")
            canvas.showToast("指示書を整形しました")
            return
        }

        let apiKey = (try? KeychainSecretStore.forProvider(config.provider).read()) ?? ""
        if config.provider.requiresAPIKey && apiKey.isEmpty {
            instructionPanel.setStatus("API キーを設定してください")
            onOpenSettings?()
            return
        }
        guard let png = captureDocument.png() else {
            return
        }

        let marks = captureDocument.marks
        let baseImage = captureDocument.image
        instructionPanel.setBusy(true, message: "\(config.provider.displayName) で指示書を作成中…")

        aiTask?.cancel()
        aiTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.instructionPanel.setBusy(false)
                self.aiTask = nil
            }
            do {
                let ocrText = try? await Task.detached { try OCRService.local(baseImage) }.value
                let markdown = try await AIClient.generateInstructionBrief(
                    png: png,
                    note: rawNote,
                    marks: marks,
                    ocrText: ocrText,
                    config: config,
                    apiKey: apiKey
                )
                self.instructionPanel.text = markdown
                self.instructionPanel.setStatus("AI 指示書を作成しました")
                self.canvas.showToast("指示書を作成しました")
            } catch {
                self.instructionPanel.setStatus(error.localizedDescription)
            }
        }
    }

    private func annotateWithAI(_ instruction: String) {
        let trimmed = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            instructionPanel.setStatus("先に音声またはテキストで指示を入力してください")
            return
        }

        let config = aiSettings.configuration
        guard config.provider != .localOnly else {
            instructionPanel.setStatus("AI注釈には設定で Ollama または API を選択してください")
            onOpenSettings?()
            return
        }

        let apiKey = (try? KeychainSecretStore.forProvider(config.provider).read()) ?? ""
        if config.provider.requiresAPIKey && apiKey.isEmpty {
            instructionPanel.setStatus("API キーを設定してください")
            onOpenSettings?()
            return
        }
        guard let png = captureDocument.png() else {
            return
        }

        let image = captureDocument.image
        let imageSize = CGSize(width: image.width, height: image.height)
        instructionPanel.setBusy(true, message: "AI が注釈位置を計算しています…")

        aiTask?.cancel()
        aiTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.instructionPanel.setBusy(false)
                self.aiTask = nil
            }
            do {
                let blocks = (try? await Task.detached { try OCRService.localDetailed(image) }.value) ?? []
                let spec = try await AIClient.suggestAnnotations(
                    png: png,
                    instruction: trimmed,
                    imageSize: imageSize,
                    ocrBlocks: blocks,
                    config: config,
                    apiKey: apiKey
                )
                try spec.apply(to: self.captureDocument)
                self.refresh()
                self.instructionPanel.setStatus("AI が \(spec.annotations.count) 件の注釈を配置しました")
                self.canvas.showToast("AI が注釈を配置しました (⌘Z で戻せます)")
            } catch {
                self.instructionPanel.setStatus(error.localizedDescription)
            }
        }
    }

    private func copyMarkdown(_ markdown: String) {
        let content = markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? InstructionBriefFormatter.format(
                imageFilename: nil,
                imageSize: captureDocument.outputSize,
                note: "",
                marks: captureDocument.marks
            )
            : markdown

        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(content, forType: .string) {
            instructionPanel.setStatus("Markdown をコピーしました")
            canvas.showToast("指示書をコピーしました")
        }
    }

    private func saveImageWithMarkdown(_ markdown: String) {
        canvas.commitInlineTextIfNeeded()
        guard let window else { return }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = "SnapLite-\(Int(Date().timeIntervalSince1970)).png"
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let self, let pngURL = panel.url else {
                return
            }
            do {
                guard let pngData = self.captureDocument.png() else {
                    throw CocoaError(.fileWriteUnknown)
                }
                try pngData.write(to: pngURL, options: .atomic)

                let mdURL = pngURL.deletingPathExtension().appendingPathExtension("md")
                let mdContent = markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? InstructionBriefFormatter.format(
                        imageFilename: pngURL.lastPathComponent,
                        imageSize: self.captureDocument.outputSize,
                        note: "",
                        marks: self.captureDocument.marks
                    )
                    : markdown
                try mdContent.write(to: mdURL, atomically: true, encoding: .utf8)

                self.status.stringValue = "保存しました — \(pngURL.lastPathComponent) + .md"
                self.instructionPanel.setStatus("\(mdURL.lastPathComponent) も保存しました")
                self.canvas.showToast("画像と指示書(.md)を保存しました")
            } catch {
                showError("保存できませんでした", detail: error.localizedDescription)
            }
        }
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
        instructionPanel.stopSpeechIfRunning()
        aiTask?.cancel()
        onClose?()
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
