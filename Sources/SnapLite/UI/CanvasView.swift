import AppKit
import SnapLiteCore

final class CanvasView: NSView {
    let document: CaptureDocument
    var tool: Tool = .arrow
    var ink: NSColor = .systemRed
    var draft: Mark?
    var changed: (() -> Void)?

    init(document: CaptureDocument) {
        self.document = document
        super.init(frame: .zero)
        setAccessibilityLabel("スクリーンショット注釈キャンバス")
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool {
        true
    }

    var imageRect: CGRect {
        CanvasGeometry.imageRect(in: bounds, imageSize: document.size)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill()
        bounds.fill()

        guard let context = NSGraphicsContext.current?.cgContext else {
            return
        }
        let targetRect = imageRect
        guard !targetRect.isEmpty else {
            return
        }

        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: -3),
            blur: 15,
            color: NSColor.black.withAlphaComponent(0.2).cgColor
        )
        context.setFillColor(NSColor.white.cgColor)
        context.fill(targetRect)
        context.restoreGState()

        context.saveGState()
        context.translateBy(x: targetRect.minX, y: targetRect.minY)
        context.scaleBy(
            x: targetRect.width / document.size.width,
            y: targetRect.height / document.size.height
        )
        context.clip(to: CGRect(origin: .zero, size: document.size))
        document.draw(in: context, draft: draft)
        context.restoreGState()
    }

    func imagePoint(_ event: NSEvent) -> CGPoint {
        let viewPoint = convert(event.locationInWindow, from: nil)
        return CanvasGeometry.imagePoint(
            from: viewPoint,
            imageRect: imageRect,
            imageSize: document.size
        )
    }

    override func mouseDown(with event: NSEvent) {
        let targetRect = imageRect
        guard !targetRect.isEmpty,
              targetRect.contains(convert(event.locationInWindow, from: nil))
        else {
            return
        }
        window?.makeFirstResponder(self)
        let point = imagePoint(event)
        if tool == .text {
            let alert = NSAlert()
            alert.messageText = "文字を追加"
            alert.addButton(withTitle: "追加")
            alert.addButton(withTitle: "キャンセル")
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 28))
            field.placeholderString = "伝えたいことを入力"
            alert.accessoryView = field
            alert.window.initialFirstResponder = field
            if alert.runModal() == .alertFirstButtonReturn {
                let text = field.stringValue
                if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    document.add(Mark(tool: .text, start: point, end: point, text: text, color: ink))
                    changed?()
                    needsDisplay = true
                }
            }
        } else {
            draft = Mark(tool: tool, start: point, end: point, color: ink)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        draft?.end = imagePoint(event)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if var mark = draft {
            mark.end = imagePoint(event)
            if hypot(mark.end.x - mark.start.x, mark.end.y - mark.start.y) > 3 {
                document.add(mark)
                changed?()
            }
        }
        draft = nil
        needsDisplay = true
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            draft = nil
            needsDisplay = true
        } else {
            super.keyDown(with: event)
        }
    }
}
