import AppKit
import SnapLiteCore

private final class DraggableThumbnailView: NSView, NSDraggingSource {
    private let document: CaptureDocument
    private let previewImage: NSImage
    private var mouseDownPoint: CGPoint?
    private var didStartDrag = false
    private var draggedFileURL: URL?

    var onDoubleClick: (() -> Void)?

    init(document: CaptureDocument) {
        self.document = document
        let cgImage = document.rendered() ?? document.image
        self.previewImage = NSImage(cgImage: cgImage, size: document.size)
        super.init(frame: .zero)
        wantsLayer = true
        setAccessibilityLabel("撮影したスクリーンショット。ドラッグして他アプリにドロップ、ダブルクリックで編集")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        let cardBounds = bounds
        let bgPath = NSBezierPath(roundedRect: cardBounds, xRadius: 10, yRadius: 10)
        NSColor.black.withAlphaComponent(0.28).setFill()
        bgPath.fill()

        guard document.size.width > 0, document.size.height > 0 else {
            return
        }

        let insetBounds = cardBounds.insetBy(dx: 8, dy: 8)
        let scale = min(insetBounds.width / document.size.width, insetBounds.height / document.size.height)
        let drawSize = CGSize(width: document.size.width * scale, height: document.size.height * scale)
        let drawRect = CGRect(
            x: insetBounds.midX - drawSize.width / 2,
            y: insetBounds.midY - drawSize.height / 2,
            width: drawSize.width,
            height: drawSize.height
        )

        NSGraphicsContext.saveGraphicsState()
        let imageClip = NSBezierPath(roundedRect: drawRect, xRadius: 6, yRadius: 6)
        imageClip.addClip()
        previewImage.draw(in: drawRect)
        NSGraphicsContext.restoreGraphicsState()

        // Size badge in bottom-left corner
        let badgeText = "\(Int(round(document.outputSize.width))) × \(Int(round(document.outputSize.height)))" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .medium),
            .foregroundColor: NSColor.white.withAlphaComponent(0.92),
        ]
        let textSize = badgeText.size(withAttributes: attributes)
        let pillRect = CGRect(
            x: cardBounds.minX + 8,
            y: cardBounds.minY + 8,
            width: textSize.width + 12,
            height: textSize.height + 6
        )
        NSColor.black.withAlphaComponent(0.65).setFill()
        NSBezierPath(roundedRect: pillRect, xRadius: 6, yRadius: 6).fill()
        badgeText.draw(at: CGPoint(x: pillRect.minX + 6, y: pillRect.minY + 3), withAttributes: attributes)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick?()
            return
        }
        mouseDownPoint = convert(event.locationInWindow, from: nil)
        didStartDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownPoint, !didStartDrag else {
            return
        }
        let current = convert(event.locationInWindow, from: nil)
        guard hypot(current.x - start.x, current.y - start.y) > 5 else {
            return
        }
        guard let pngData = document.png() else {
            return
        }

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnapLite-\(Int(Date().timeIntervalSince1970))-\(UUID().uuidString.prefix(6)).png")
        do {
            try pngData.write(to: tempURL, options: .atomic)
        } catch {
            return
        }

        didStartDrag = true
        draggedFileURL = tempURL

        let item = NSDraggingItem(pasteboardWriter: tempURL as NSURL)
        let thumbFrame = bounds.insetBy(dx: 24, dy: 24)
        item.setDraggingFrame(thumbFrame, contents: previewImage)
        beginDraggingSession(with: [item], event: event, source: self)
    }

    func draggingSession(
        _ session: NSDraggingSession,
        sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        .copy
    }

    func draggingSession(
        _ session: NSDraggingSession,
        endedAt screenPoint: NSPoint,
        operation: NSDragOperation
    ) {
        guard let url = draggedFileURL else {
            return
        }
        draggedFileURL = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
            try? FileManager.default.removeItem(at: url)
        }
    }
}

final class QuickAccessCardController {
    let id = UUID()
    let document: CaptureDocument
    let panel: NSPanel
    private let copyButton: NSButton

    var onEdit: ((QuickAccessCardController) -> Void)?
    var onCopy: ((QuickAccessCardController) -> Bool)?
    var onSave: ((QuickAccessCardController) -> Bool)?
    var onPin: ((QuickAccessCardController) -> Void)?
    var onOCR: ((QuickAccessCardController) -> Void)?
    var onClose: ((QuickAccessCardController) -> Void)?

    static let cardSize = NSSize(width: 344, height: 246)

    init(document: CaptureDocument) {
        self.document = document

        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: Self.cardSize),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.appearance = NSAppearance(named: .darkAqua)
        self.panel = panel

        let root = NSVisualEffectView()
        root.material = .hudWindow
        root.state = .active
        root.wantsLayer = true
        root.layer?.cornerRadius = 14
        root.layer?.masksToBounds = true
        root.layer?.borderWidth = 1
        root.layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor
        panel.contentView = root

        let thumbnail = DraggableThumbnailView(document: document)

        let closeButton = NSButton(
            image: NSImage(systemSymbolName: "xmark.circle.fill", accessibilityDescription: "閉じる")!,
            target: nil,
            action: nil
        )
        closeButton.isBordered = false
        closeButton.contentTintColor = NSColor.white.withAlphaComponent(0.85)
        closeButton.toolTip = "閉じる"
        closeButton.setAccessibilityLabel("閉じる")

        let copyBtn = Self.compactButton("コピー", symbol: "doc.on.doc", accent: true)
        let saveBtn = Self.compactButton("保存", symbol: "square.and.arrow.down")
        let editBtn = Self.compactButton("編集", symbol: "pencil")
        let pinBtn = Self.compactButton("ピン", symbol: "pin")
        let ocrBtn = Self.compactButton("OCR", symbol: "text.viewfinder")
        self.copyButton = copyBtn

        let actionBar = NSStackView(views: [copyBtn, saveBtn, editBtn, pinBtn, ocrBtn])
        actionBar.orientation = .horizontal
        actionBar.distribution = .fillEqually
        actionBar.spacing = 6

        for view in [thumbnail, closeButton, actionBar] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }

        NSLayoutConstraint.activate([
            thumbnail.topAnchor.constraint(equalTo: root.topAnchor, constant: 12),
            thumbnail.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            thumbnail.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            thumbnail.bottomAnchor.constraint(equalTo: actionBar.topAnchor, constant: -10),

            closeButton.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),
            closeButton.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            closeButton.widthAnchor.constraint(equalToConstant: 22),
            closeButton.heightAnchor.constraint(equalToConstant: 22),

            actionBar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            actionBar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            actionBar.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12),
            actionBar.heightAnchor.constraint(equalToConstant: 28),
        ])

        closeButton.target = self
        closeButton.action = #selector(closeAction)
        copyBtn.target = self
        copyBtn.action = #selector(copyAction)
        saveBtn.target = self
        saveBtn.action = #selector(saveAction)
        editBtn.target = self
        editBtn.action = #selector(editAction)
        pinBtn.target = self
        pinBtn.action = #selector(pinAction)
        ocrBtn.target = self
        ocrBtn.action = #selector(ocrAction)

        thumbnail.onDoubleClick = { [weak self] in
            self?.editAction()
        }
    }

    private static func compactButton(
        _ title: String,
        symbol: String,
        accent: Bool = false
    ) -> NSButton {
        let button = NSButton(title: title, target: nil, action: nil)
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.font = .systemFont(ofSize: 11, weight: .medium)
        button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
        button.imagePosition = .imageLeading
        button.setAccessibilityLabel(title)
        if accent {
            button.bezelColor = .controlAccentColor
        }
        return button
    }

    @objc private func closeAction() {
        onClose?(self)
    }

    @objc private func editAction() {
        onEdit?(self)
    }

    @objc private func pinAction() {
        onPin?(self)
    }

    @objc private func ocrAction() {
        onOCR?(self)
    }

    @objc private func saveAction() {
        if onSave?(self) == true {
            onClose?(self)
        }
    }

    @objc private func copyAction() {
        guard onCopy?(self) == true else {
            return
        }
        copyButton.title = "完了"
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self else {
                return
            }
            self.onClose?(self)
        }
    }
}

final class QuickAccessOverlayController {
    private let maxCards = 5
    private var cards: [QuickAccessCardController] = []

    var onEdit: ((CaptureDocument) -> Void)?
    var onCopy: ((CaptureDocument) -> Bool)?
    var onSave: ((CaptureDocument) -> Bool)?
    var onPin: ((CaptureDocument) -> Void)?
    var onOCR: ((CaptureDocument) -> Void)?

    var latestPanel: NSPanel? {
        cards.last?.panel
    }

    @discardableResult
    func show(document: CaptureDocument) -> NSPanel {
        if cards.count >= maxCards, let oldest = cards.first {
            dismiss(oldest)
        }

        let card = QuickAccessCardController(document: document)
        card.onEdit = { [weak self] item in
            self?.dismiss(item)
            self?.onEdit?(item.document)
        }
        card.onCopy = { [weak self] item in
            self?.onCopy?(item.document) ?? false
        }
        card.onSave = { [weak self] item in
            self?.onSave?(item.document) ?? false
        }
        card.onPin = { [weak self] item in
            self?.dismiss(item)
            self?.onPin?(item.document)
        }
        card.onOCR = { [weak self] item in
            self?.onOCR?(item.document)
        }
        card.onClose = { [weak self] item in
            self?.dismiss(item)
        }

        cards.append(card)
        layoutCards()
        NSApp.unhide(nil)
        card.panel.orderFrontRegardless()
        return card.panel
    }

    func dismissAll() {
        for card in cards {
            card.panel.close()
        }
        cards.removeAll()
    }

    private func dismiss(_ card: QuickAccessCardController) {
        card.panel.close()
        cards.removeAll { $0.id == card.id }
        layoutCards()
    }

    private func layoutCards() {
        let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        guard let visible = screen?.visibleFrame else {
            return
        }

        let cardSize = QuickAccessCardController.cardSize
        let spacing: CGFloat = 12
        let leftX = visible.minX + 20
        var nextY = visible.minY + 20

        for card in cards {
            let maxY = visible.maxY - cardSize.height - 20
            let clampedY = min(nextY, maxY)
            card.panel.setFrameOrigin(NSPoint(x: leftX, y: clampedY))
            nextY += cardSize.height + spacing
        }
    }
}
