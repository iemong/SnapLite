import AppKit

final class InstructionPanelView: NSView {
    private let speech = SpeechInputController()
    private let micButton: NSButton
    private let formatButton: NSButton
    private let annotateButton: NSButton
    private let copyMDButton: NSButton
    private let savePairButton: NSButton
    private let statusLabel = NSTextField(labelWithString: "音声またはテキストで指示を入力")
    private let textView: NSTextView

    private var baseTextBeforeSpeech = ""
    private var isBusy = false

    var text: String {
        get { textView.string }
        set { textView.string = newValue }
    }

    var onFormatBrief: ((String) -> Void)?
    var onAnnotateWithAI: ((String) -> Void)?
    var onCopyMarkdown: ((String) -> Void)?
    var onSaveWithMarkdown: ((String) -> Void)?

    override init(frame frameRect: NSRect) {
        self.micButton = actionButton("音声入力", "mic.fill", target: NSNull(), action: #selector(toggleSpeech))
        self.formatButton = actionButton("AI整形", "wand.and.stars", target: NSNull(), action: #selector(formatAction))
        self.annotateButton = actionButton("AI注釈", "sparkles.rectangle.stack", target: NSNull(), action: #selector(annotateAction))
        self.copyMDButton = actionButton("MDコピー", "doc.on.doc", target: NSNull(), action: #selector(copyAction))
        self.savePairButton = actionButton("画像+MD保存", "square.and.arrow.down", target: NSNull(), action: #selector(savePairAction))
        self.textView = NSTextView()

        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

        setupUI()
        configureSpeechCallbacks()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        speech.stop()
    }

    func setStatus(_ message: String) {
        statusLabel.stringValue = message
    }

    func setBusy(_ busy: Bool, message: String? = nil) {
        isBusy = busy
        formatButton.isEnabled = !busy
        annotateButton.isEnabled = !busy
        if let message {
            statusLabel.stringValue = message
        }
    }

    func stopSpeechIfRunning() {
        if speech.isRecording {
            speech.stop()
        }
    }

    private func setupUI() {
        let separator = NSBox()
        separator.boxType = .separator

        let heading = NSTextField(labelWithString: "AI 指示書 / 音声メモ")
        heading.font = .systemFont(ofSize: 13, weight: .semibold)

        micButton.target = self
        micButton.action = #selector(toggleSpeech)
        micButton.controlSize = .small

        formatButton.target = self
        formatButton.action = #selector(formatAction)
        formatButton.controlSize = .small
        formatButton.toolTip = "音声・メモと注釈を Markdown 指示書に整形"

        annotateButton.target = self
        annotateButton.action = #selector(annotateAction)
        annotateButton.controlSize = .small
        annotateButton.toolTip = "指示内容から AI がキャンバスへ枠・矢印・番号を自動配置"

        copyMDButton.target = self
        copyMDButton.action = #selector(copyAction)
        copyMDButton.controlSize = .small

        savePairButton.target = self
        savePairButton.action = #selector(savePairAction)
        savePairButton.controlSize = .small

        statusLabel.font = .systemFont(ofSize: 11)
        statusLabel.textColor = .secondaryLabelColor
        statusLabel.lineBreakMode = .byTruncatingTail

        let headerRow = NSStackView(views: [heading, NSView(), micButton])
        headerRow.orientation = .horizontal
        headerRow.alignment = .centerY

        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .bezelBorder

        textView.isEditable = true
        textView.isRichText = false
        textView.font = .systemFont(ofSize: 13)
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.isVerticallyResizable = true
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.setAccessibilityLabel("指示書テキスト")
        scroll.documentView = textView

        let aiRow = NSStackView(views: [formatButton, annotateButton])
        aiRow.orientation = .horizontal
        aiRow.distribution = .fillEqually
        aiRow.spacing = 6

        let exportRow = NSStackView(views: [copyMDButton, savePairButton])
        exportRow.orientation = .horizontal
        exportRow.distribution = .fillEqually
        exportRow.spacing = 6

        for view in [separator, headerRow, statusLabel, scroll, aiRow, exportRow] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }

        NSLayoutConstraint.activate([
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.topAnchor.constraint(equalTo: topAnchor),
            separator.bottomAnchor.constraint(equalTo: bottomAnchor),
            separator.widthAnchor.constraint(equalToConstant: 1),

            headerRow.topAnchor.constraint(equalTo: topAnchor, constant: 12),
            headerRow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            headerRow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),

            statusLabel.topAnchor.constraint(equalTo: headerRow.bottomAnchor, constant: 6),
            statusLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            statusLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),

            scroll.topAnchor.constraint(equalTo: statusLabel.bottomAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            scroll.bottomAnchor.constraint(equalTo: aiRow.topAnchor, constant: -10),

            aiRow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            aiRow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            aiRow.bottomAnchor.constraint(equalTo: exportRow.topAnchor, constant: -6),

            exportRow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            exportRow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            exportRow.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -12),
        ])
    }

    private func configureSpeechCallbacks() {
        speech.onStateChange = { [weak self] recording, message in
            guard let self else {
                return
            }
            self.statusLabel.stringValue = message
            if recording {
                self.micButton.title = "停止"
                self.micButton.image = NSImage(systemSymbolName: "stop.fill", accessibilityDescription: "停止")
                self.micButton.bezelColor = .systemRed
            } else {
                self.micButton.title = "音声入力"
                self.micButton.image = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: "音声入力")
                self.micButton.bezelColor = nil
            }
        }

        speech.onTranscript = { [weak self] transcript in
            guard let self else {
                return
            }
            if self.baseTextBeforeSpeech.isEmpty {
                self.textView.string = transcript
            } else {
                self.textView.string = self.baseTextBeforeSpeech + "\n" + transcript
            }
        }

        speech.onError = { [weak self] message in
            self?.statusLabel.stringValue = message
        }
    }

    @objc private func toggleSpeech() {
        if speech.isRecording {
            speech.stop()
        } else {
            baseTextBeforeSpeech = textView.string.trimmingCharacters(in: .whitespacesAndNewlines)
            speech.start()
        }
    }

    @objc private func formatAction() {
        guard !isBusy else { return }
        speech.stop()
        onFormatBrief?(textView.string)
    }

    @objc private func annotateAction() {
        guard !isBusy else { return }
        speech.stop()
        onAnnotateWithAI?(textView.string)
    }

    @objc private func copyAction() {
        onCopyMarkdown?(textView.string)
    }

    @objc private func savePairAction() {
        speech.stop()
        onSaveWithMarkdown?(textView.string)
    }
}
