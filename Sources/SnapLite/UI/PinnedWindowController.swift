import AppKit
import SnapLiteCore

private final class PinnedImageView: NSView {
    private let image: NSImage
    private let controlsPill = NSVisualEffectView()
    private var trackingArea: NSTrackingArea?

    var onCopy: (() -> Void)?
    var onSave: (() -> Void)?
    var onEdit: (() -> Void)?
    var onOCR: (() -> Void)?
    var onClose: (() -> Void)?
    var onZoomBy: ((CGFloat) -> Void)?
    var onResetZoom: (() -> Void)?
    var onAdjustOpacityBy: ((CGFloat) -> Void)?
    var onSetOpacity: ((CGFloat) -> Void)?

    init(image: NSImage) {
        self.image = image
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 10
        layer?.masksToBounds = true
        layer?.borderWidth = 1
        layer?.borderColor = NSColor.white.withAlphaComponent(0.22).cgColor

        setupControlsPill()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupControlsPill() {
        controlsPill.material = .hudWindow
        controlsPill.state = .active
        controlsPill.appearance = NSAppearance(named: .darkAqua)
        controlsPill.wantsLayer = true
        controlsPill.layer?.cornerRadius = 8
        controlsPill.layer?.masksToBounds = true
        controlsPill.alphaValue = 0

        let copyBtn = pillIconButton("doc.on.doc", tooltip: "コピー (⌘C)", action: #selector(copyAction))
        let editBtn = pillIconButton("pencil", tooltip: "注釈で編集", action: #selector(editAction))
        let closeBtn = pillIconButton("xmark", tooltip: "閉じる (Esc)", action: #selector(closeAction))

        let stack = NSStackView(views: [copyBtn, editBtn, closeBtn])
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false

        controlsPill.addSubview(stack)
        controlsPill.translatesAutoresizingMaskIntoConstraints = false
        addSubview(controlsPill)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: controlsPill.topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: controlsPill.bottomAnchor, constant: -4),
            stack.leadingAnchor.constraint(equalTo: controlsPill.leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: controlsPill.trailingAnchor, constant: -6),

            controlsPill.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            controlsPill.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
        ])
    }

    private func pillIconButton(_ symbol: String, tooltip: String, action: Selector) -> NSButton {
        let button = NSButton(
            image: NSImage(systemSymbolName: symbol, accessibilityDescription: tooltip)!,
            target: self,
            action: action
        )
        button.isBordered = false
        button.contentTintColor = .white
        button.toolTip = tooltip
        button.setAccessibilityLabel(tooltip)
        return button
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            controlsPill.animator().alphaValue = 1
        }
    }

    override func mouseExited(with event: NSEvent) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            controlsPill.animator().alphaValue = 0
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        image.draw(in: bounds)
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onEdit?()
        } else {
            super.mouseDown(with: event)
        }
    }

    override func scrollWheel(with event: NSEvent) {
        let delta = event.scrollingDeltaY
        guard abs(delta) > 0.01 else {
            return
        }
        if event.modifierFlags.contains(.option) {
            onAdjustOpacityBy?(delta * 0.01)
        } else {
            let factor = 1 + (delta * 0.01)
            onZoomBy?(max(0.85, min(1.15, factor)))
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.target = self
            return item
        }

        _ = add("画像をコピー", #selector(copyAction), key: "c")
        _ = add("PNGとして保存…", #selector(saveAction))
        _ = add("注釈エディタで開く", #selector(editAction))
        _ = add("OCRを実行", #selector(ocrAction))
        menu.addItem(.separator())

        let opacityMenu = NSMenu()
        for (title, selector) in [
            ("100%", #selector(setOpacity100)),
            ("80%", #selector(setOpacity80)),
            ("50%", #selector(setOpacity50)),
        ] {
            let item = opacityMenu.addItem(withTitle: title, action: selector, keyEquivalent: "")
            item.target = self
        }
        let opacityItem = menu.addItem(withTitle: "透明度", action: nil, keyEquivalent: "")
        opacityItem.submenu = opacityMenu

        _ = add("元のサイズに戻す", #selector(resetZoomAction), key: "0")
        menu.addItem(.separator())
        _ = add("ピン留めを閉じる", #selector(closeAction), key: "w")
        return menu
    }

    @objc private func copyAction() { onCopy?() }
    @objc private func saveAction() { onSave?() }
    @objc private func editAction() { onEdit?() }
    @objc private func ocrAction() { onOCR?() }
    @objc private func closeAction() { onClose?() }
    @objc private func resetZoomAction() { onResetZoom?() }
    @objc private func setOpacity100() { onSetOpacity?(1.0) }
    @objc private func setOpacity80() { onSetOpacity?(0.8) }
    @objc private func setOpacity50() { onSetOpacity?(0.5) }
}

final class PinnedWindowController: NSWindowController, NSWindowDelegate {
    let id = UUID()
    let captureDocument: CaptureDocument
    private let baseSize: NSSize
    private var currentScale: CGFloat = 1.0

    var onCopy: ((CaptureDocument) -> Bool)?
    var onSave: ((CaptureDocument) -> Bool)?
    var onEdit: ((CaptureDocument) -> Void)?
    var onOCR: ((CaptureDocument) -> Void)?
    var onClose: ((PinnedWindowController) -> Void)?

    init(document: CaptureDocument) {
        self.captureDocument = document
        let cgImage = document.rendered() ?? document.image
        let nsImage = NSImage(cgImage: cgImage, size: document.size)

        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let maxWidth = screenFrame.width * 0.52
        let maxHeight = screenFrame.height * 0.52
        let fitScale = min(1.0, min(maxWidth / max(1, document.size.width), maxHeight / max(1, document.size.height)))
        let initialSize = NSSize(
            width: max(180, round(document.size.width * fitScale)),
            height: max(120, round(document.size.height * fitScale))
        )
        self.baseSize = initialSize

        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: initialSize),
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

        super.init(window: panel)
        panel.delegate = self

        let contentView = PinnedImageView(image: nsImage)
        panel.contentView = contentView
        panel.center()

        contentView.onCopy = { [weak self] in
            guard let self else { return }
            _ = self.onCopy?(self.captureDocument)
        }
        contentView.onSave = { [weak self] in
            guard let self else { return }
            _ = self.onSave?(self.captureDocument)
        }
        contentView.onEdit = { [weak self] in
            guard let self else { return }
            self.onEdit?(self.captureDocument)
        }
        contentView.onOCR = { [weak self] in
            guard let self else { return }
            self.onOCR?(self.captureDocument)
        }
        contentView.onClose = { [weak self] in
            self?.close()
        }
        contentView.onZoomBy = { [weak self] factor in
            self?.applyScale((self?.currentScale ?? 1.0) * factor)
        }
        contentView.onResetZoom = { [weak self] in
            self?.applyScale(1.0)
        }
        contentView.onAdjustOpacityBy = { [weak self] delta in
            guard let window = self?.window else { return }
            window.alphaValue = max(0.25, min(1.0, window.alphaValue + delta))
        }
        contentView.onSetOpacity = { [weak self] alpha in
            self?.window?.alphaValue = alpha
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func applyScale(_ targetScale: CGFloat) {
        guard let window else {
            return
        }
        currentScale = max(0.25, min(3.0, targetScale))
        let newSize = NSSize(
            width: max(120, round(baseSize.width * currentScale)),
            height: max(80, round(baseSize.height * currentScale))
        )
        let center = NSPoint(x: window.frame.midX, y: window.frame.midY)
        let frame = NSRect(
            x: round(center.x - newSize.width / 2),
            y: round(center.y - newSize.height / 2),
            width: newSize.width,
            height: newSize.height
        )
        window.setFrame(frame, display: true)
    }

    func windowWillClose(_ notification: Notification) {
        onClose?(self)
    }
}

final class PinnedWindowManager {
    private var controllers: [PinnedWindowController] = []

    var onCopy: ((CaptureDocument) -> Bool)?
    var onSave: ((CaptureDocument) -> Bool)?
    var onEdit: ((CaptureDocument) -> Void)?
    var onOCR: ((CaptureDocument) -> Void)?

    var activeWindows: [NSWindow] {
        controllers.compactMap(\.window)
    }

    @discardableResult
    func pin(document: CaptureDocument) -> PinnedWindowController {
        let controller = PinnedWindowController(document: document)
        controller.onCopy = onCopy
        controller.onSave = onSave
        controller.onEdit = onEdit
        controller.onOCR = onOCR
        controller.onClose = { [weak self] closed in
            self?.controllers.removeAll { $0.id == closed.id }
        }
        controllers.append(controller)
        controller.showWindow(nil)
        controller.window?.orderFrontRegardless()
        return controller
    }

    func handleKeyDown(_ event: NSEvent) -> Bool {
        guard let keyWindow = NSApp.keyWindow,
              let active = controllers.first(where: { $0.window == keyWindow })
        else {
            return false
        }
        if event.keyCode == 53 {
            active.close()
            return true
        }
        if event.modifierFlags.contains(.command) {
            switch event.charactersIgnoringModifiers {
            case "w":
                active.close()
                return true
            case "c":
                _ = onCopy?(active.captureDocument)
                return true
            case "0":
                active.applyScale(1.0)
                return true
            case "=", "+":
                active.applyScale(1.2)
                return true
            case "-":
                active.applyScale(0.8)
                return true
            default:
                break
            }
        }
        return false
    }

    func closeAll() {
        let snapshot = controllers
        controllers.removeAll()
        snapshot.forEach { $0.close() }
    }
}
