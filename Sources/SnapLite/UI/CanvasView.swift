import AppKit
import SnapLiteCore

final class CanvasView: NSView, NSTextFieldDelegate {
    let document: CaptureDocument
    var tool: Tool = .arrow {
        didSet {
            if tool != .select {
                selectedMarkID = nil
                movingOffset = .zero
            }
            if tool != .text {
                cancelInlineText()
            }
            window?.invalidateCursorRects(for: self)
            needsDisplay = true
        }
    }
    var ink: NSColor = ColorPalette.swatches[0].color
    var strokeWidth: CGFloat = StrokeWidthPreset.medium.width
    var draft: Mark?
    var selectedMarkID: UUID?
    var changed: (() -> Void)?

    private var movingOffset: CGSize = .zero
    private var dragStartDocumentPoint: CGPoint?
    private var cropDraftStart: CGPoint?
    private var cropDraftRect: CGRect?

    private var inlineTextField: NSTextField?
    private var inlineTextDocumentPoint: CGPoint?

    private let toastView = NSVisualEffectView()
    private let toastLabel = NSTextField(labelWithString: "")
    private var toastWorkItem: DispatchWorkItem?

    init(document: CaptureDocument) {
        self.document = document
        super.init(frame: .zero)
        setAccessibilityLabel("スクリーンショット注釈キャンバス")
        setupToast()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool {
        true
    }

    var imageRect: CGRect {
        CanvasGeometry.imageRect(in: bounds, imageSize: document.outputSize)
    }

    private func setupToast() {
        toastView.material = .hudWindow
        toastView.state = .active
        toastView.appearance = NSAppearance(named: .darkAqua)
        toastView.wantsLayer = true
        toastView.layer?.cornerRadius = 14
        toastView.layer?.masksToBounds = true
        toastView.alphaValue = 0
        toastView.isHidden = true

        toastLabel.font = .systemFont(ofSize: 12, weight: .semibold)
        toastLabel.textColor = .white
        toastLabel.translatesAutoresizingMaskIntoConstraints = false
        toastView.addSubview(toastLabel)
        toastView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(toastView)

        NSLayoutConstraint.activate([
            toastLabel.topAnchor.constraint(equalTo: toastView.topAnchor, constant: 6),
            toastLabel.bottomAnchor.constraint(equalTo: toastView.bottomAnchor, constant: -6),
            toastLabel.leadingAnchor.constraint(equalTo: toastView.leadingAnchor, constant: 14),
            toastLabel.trailingAnchor.constraint(equalTo: toastView.trailingAnchor, constant: -14),

            toastView.centerXAnchor.constraint(equalTo: centerXAnchor),
            toastView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -18),
        ])
    }

    func showToast(_ message: String) {
        toastWorkItem?.cancel()
        toastLabel.stringValue = message
        toastView.isHidden = false
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.15
            toastView.animator().alphaValue = 1
        }
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.25
                self.toastView.animator().alphaValue = 0
            } completionHandler: {
                self.toastView.isHidden = true
            }
        }
        toastWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.25, execute: item)
    }

    override func resetCursorRects() {
        let cursor: NSCursor = switch tool {
        case .select: .arrow
        case .text: .iBeam
        default: .crosshair
        }
        addCursorRect(bounds, cursor: cursor)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()

        guard let context = NSGraphicsContext.current?.cgContext else {
            return
        }
        let targetRect = imageRect
        guard !targetRect.isEmpty,
              document.outputSize.width > 0,
              document.outputSize.height > 0
        else {
            return
        }

        if !document.background.isEnabled {
            context.saveGState()
            context.setShadow(
                offset: CGSize(width: 0, height: -3),
                blur: 15,
                color: NSColor.black.withAlphaComponent(0.2).cgColor
            )
            context.setFillColor(NSColor.white.cgColor)
            context.fill(targetRect)
            context.restoreGState()
        }

        context.saveGState()
        context.translateBy(x: targetRect.minX, y: targetRect.minY)
        context.scaleBy(
            x: targetRect.width / document.outputSize.width,
            y: targetRect.height / document.outputSize.height
        )
        context.clip(to: CGRect(origin: .zero, size: document.outputSize))
        document.draw(
            in: context,
            draft: draft,
            selectedMarkID: selectedMarkID,
            movingOffset: movingOffset
        )

        if let cropDraftRect, !cropDraftRect.isEmpty {
            drawCropOverlay(cropDraftRect, in: context)
        }
        context.restoreGState()
    }

    private func drawCropOverlay(_ docCropRect: CGRect, in context: CGContext) {
        let padding = document.contentPadding
        let visible = document.visibleRect
        let outRect = CGRect(
            x: docCropRect.minX - visible.minX + padding,
            y: docCropRect.minY - visible.minY + padding,
            width: docCropRect.width,
            height: docCropRect.height
        )
        let total = CGRect(origin: .zero, size: document.outputSize)

        context.saveGState()
        let path = CGMutablePath()
        path.addRect(total)
        path.addRect(outRect)
        context.addPath(path)
        context.setFillColor(NSColor.black.withAlphaComponent(0.48).cgColor)
        context.fillPath(using: .evenOdd)

        context.setStrokeColor(NSColor.white.cgColor)
        context.setLineWidth(2)
        context.stroke(outRect)

        let label = "\(Int(round(docCropRect.width))) × \(Int(round(docCropRect.height)))" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 16, weight: .semibold),
            .foregroundColor: NSColor.white,
        ]
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        label.draw(at: CGPoint(x: outRect.minX + 8, y: outRect.minY + 8), withAttributes: attrs)
        NSGraphicsContext.restoreGraphicsState()
        context.restoreGState()
    }

    func documentPoint(for event: NSEvent) -> CGPoint {
        let viewPoint = convert(event.locationInWindow, from: nil)
        return CanvasGeometry.documentPoint(
            from: viewPoint,
            imageRect: imageRect,
            outputSize: document.outputSize,
            visibleRect: document.visibleRect,
            contentPadding: document.contentPadding
        )
    }

    override func mouseDown(with event: NSEvent) {
        let targetRect = imageRect
        let viewPoint = convert(event.locationInWindow, from: nil)
        guard !targetRect.isEmpty, targetRect.contains(viewPoint) else {
            commitInlineTextIfNeeded()
            selectedMarkID = nil
            needsDisplay = true
            return
        }

        if inlineTextField != nil {
            commitInlineTextIfNeeded()
        }

        window?.makeFirstResponder(self)
        let point = documentPoint(for: event)

        switch tool {
        case .select:
            if let hit = document.hitTestMark(at: point) {
                selectedMarkID = hit.id
                dragStartDocumentPoint = point
                movingOffset = .zero
            } else {
                selectedMarkID = nil
                dragStartDocumentPoint = nil
            }
            changed?()
            needsDisplay = true

        case .text:
            beginInlineText(atDocumentPoint: point, viewPoint: viewPoint)

        case .counter:
            draft = Mark(
                tool: .counter,
                start: point,
                end: point,
                number: document.nextCounterNumber,
                color: ink,
                strokeWidth: strokeWidth
            )
            needsDisplay = true

        case .crop:
            cropDraftStart = point
            cropDraftRect = CGRect(origin: point, size: .zero)
            needsDisplay = true

        case .arrow, .rectangle, .highlight, .pixelate:
            draft = Mark(
                tool: tool,
                start: point,
                end: point,
                color: ink,
                strokeWidth: strokeWidth
            )
            needsDisplay = true
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let point = documentPoint(for: event)
        switch tool {
        case .select:
            guard selectedMarkID != nil, let start = dragStartDocumentPoint else {
                return
            }
            movingOffset = CGSize(width: point.x - start.x, height: point.y - start.y)
            needsDisplay = true

        case .counter:
            draft?.start = point
            draft?.end = point
            needsDisplay = true

        case .crop:
            guard let start = cropDraftStart else {
                return
            }
            cropDraftRect = CGRect(
                x: min(start.x, point.x),
                y: min(start.y, point.y),
                width: abs(point.x - start.x),
                height: abs(point.y - start.y)
            ).integral
            needsDisplay = true

        case .arrow, .rectangle, .highlight, .pixelate:
            draft?.end = point
            needsDisplay = true

        case .text:
            break
        }
    }

    override func mouseUp(with event: NSEvent) {
        let point = documentPoint(for: event)
        switch tool {
        case .select:
            if let id = selectedMarkID, movingOffset != .zero {
                document.moveMark(id: id, dx: movingOffset.width, dy: movingOffset.height)
                movingOffset = .zero
                dragStartDocumentPoint = nil
                changed?()
            }
            movingOffset = .zero
            dragStartDocumentPoint = nil
            needsDisplay = true

        case .counter:
            if var mark = draft {
                mark.start = point
                mark.end = point
                document.add(mark)
                changed?()
            }
            draft = nil
            needsDisplay = true

        case .crop:
            if let rect = cropDraftRect, rect.width >= 16, rect.height >= 16 {
                document.setCrop(rect)
                changed?()
            }
            cropDraftStart = nil
            cropDraftRect = nil
            needsDisplay = true

        case .arrow, .rectangle, .highlight, .pixelate:
            if var mark = draft {
                mark.end = point
                if hypot(mark.end.x - mark.start.x, mark.end.y - mark.start.y) > 3 {
                    document.add(mark)
                    changed?()
                }
            }
            draft = nil
            needsDisplay = true

        case .text:
            break
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            draft = nil
            cropDraftStart = nil
            cropDraftRect = nil
            selectedMarkID = nil
            movingOffset = .zero
            cancelInlineText()
            changed?()
            needsDisplay = true
            return
        }
        if event.keyCode == 51 || event.keyCode == 117 {
            if deleteSelectedMark() {
                return
            }
        }
        super.keyDown(with: event)
    }

    @discardableResult
    func deleteSelectedMark() -> Bool {
        guard let selectedMarkID else {
            return false
        }
        document.removeMark(id: selectedMarkID)
        self.selectedMarkID = nil
        movingOffset = .zero
        changed?()
        needsDisplay = true
        return true
    }

    private func beginInlineText(atDocumentPoint docPoint: CGPoint, viewPoint: CGPoint) {
        cancelInlineText()

        let fieldWidth: CGFloat = 240
        let fieldHeight: CGFloat = 32
        let clampedX = min(max(8, viewPoint.x), max(8, bounds.width - fieldWidth - 8))
        let clampedY = min(max(8, viewPoint.y - fieldHeight / 2), max(8, bounds.height - fieldHeight - 8))

        let field = NSTextField(frame: NSRect(x: clampedX, y: clampedY, width: fieldWidth, height: fieldHeight))
        field.placeholderString = "テキストを入力して Enter"
        field.font = .systemFont(ofSize: 15, weight: .semibold)
        field.textColor = .white
        field.backgroundColor = ink.withAlphaComponent(0.92)
        field.drawsBackground = true
        field.isBezeled = true
        field.bezelStyle = .roundedBezel
        field.delegate = self

        addSubview(field)
        inlineTextField = field
        inlineTextDocumentPoint = docPoint
        window?.makeFirstResponder(field)
    }

    func commitInlineTextIfNeeded() {
        guard let field = inlineTextField, let point = inlineTextDocumentPoint else {
            return
        }
        inlineTextField = nil
        inlineTextDocumentPoint = nil

        let text = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        field.removeFromSuperview()
        if !text.isEmpty {
            document.add(
                Mark(
                    tool: .text,
                    start: point,
                    end: point,
                    text: text,
                    color: ink,
                    strokeWidth: strokeWidth
                )
            )
            changed?()
            needsDisplay = true
        }
        window?.makeFirstResponder(self)
    }

    private func cancelInlineText() {
        inlineTextField?.removeFromSuperview()
        inlineTextField = nil
        inlineTextDocumentPoint = nil
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            commitInlineTextIfNeeded()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            cancelInlineText()
            window?.makeFirstResponder(self)
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        commitInlineTextIfNeeded()
    }
}
