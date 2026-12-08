import AppKit
import CoreImage

enum Tool: Int, CaseIterable {
    case arrow, rectangle, text, pixelate
    var title: String { ["矢印", "枠", "文字", "モザイク"][rawValue] }
    var symbol: String { ["arrow.up.right", "rectangle", "textformat", "square.grid.3x3.fill"][rawValue] }
}
struct Mark {
    var tool: Tool
    var start: CGPoint
    var end: CGPoint
    var text = ""
    var color: NSColor = .systemRed
    var rect: CGRect { CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x-start.x), height: abs(end.y-start.y)) }
}
final class CaptureDocument {
    let image: CGImage
    let pixelated: CGImage?
    var marks: [Mark] = []
    private var undone: [Mark] = []
    var size: CGSize { CGSize(width: image.width, height: image.height) }
    init(image: CGImage) {
        self.image = image
        let source = CIImage(cgImage: image)
        let filtered = source.clampedToExtent().applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: 18])
        pixelated = CIContext().createCGImage(filtered, from: source.extent)
    }
    func add(_ mark: Mark) { marks.append(mark); undone.removeAll() }
    func undo() { if let mark = marks.popLast() { undone.append(mark) } }
    func redo() { if let mark = undone.popLast() { marks.append(mark) } }
    var canUndo: Bool { !marks.isEmpty }
    var canRedo: Bool { !undone.isEmpty }
    func draw(in context: CGContext, draft: Mark? = nil) {
        let bounds = CGRect(origin: .zero, size: size)
        context.draw(image, in: bounds)
        // Redaction is applied to the base pixels, then annotations are rendered on top.
        let all = marks + (draft.map { [$0] } ?? [])
        for mark in all where mark.tool == .pixelate {
            context.saveGState()
            context.clip(to: mark.rect)
            if let pixelated { context.draw(pixelated, in: bounds) }
            else { context.setFillColor(NSColor.black.cgColor); context.fill(mark.rect) }
            context.restoreGState()
        }
        for mark in all where mark.tool != .pixelate {
            context.saveGState()
            context.setStrokeColor(mark.color.cgColor)
            context.setFillColor(mark.color.cgColor)
            context.setLineWidth(5)
            context.setLineCap(.round)
            switch mark.tool {
            case .arrow:
                context.move(to: mark.start); context.addLine(to: mark.end); context.strokePath()
                let angle = atan2(mark.end.y-mark.start.y, mark.end.x-mark.start.x)
                let length: CGFloat = min(22, hypot(mark.end.x-mark.start.x, mark.end.y-mark.start.y) * 0.4)
                context.move(to: mark.end)
                context.addLine(to: CGPoint(x: mark.end.x-length*cos(angle-0.5), y: mark.end.y-length*sin(angle-0.5)))
                context.addLine(to: CGPoint(x: mark.end.x-length*cos(angle+0.5), y: mark.end.y-length*sin(angle+0.5)))
                context.closePath(); context.fillPath()
            case .rectangle: context.stroke(mark.rect)
            case .text:
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
                (mark.text as NSString).draw(at: mark.start, withAttributes: [.font: NSFont.systemFont(ofSize: 30, weight: .semibold), .foregroundColor: mark.color])
                NSGraphicsContext.restoreGraphicsState()
            case .pixelate: break
            }
            context.restoreGState()
        }
    }
    func rendered() -> CGImage? {
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        draw(in: context)
        return context.makeImage()
    }
    func png() -> Data? {
        guard let image = rendered() else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }
}
final class CanvasView: NSView {
    let document: CaptureDocument
    var tool: Tool = .arrow
    var ink: NSColor = .systemRed
    var draft: Mark?
    var changed: (() -> Void)?
    init(document: CaptureDocument) { self.document = document; super.init(frame: .zero); setAccessibilityLabel("スクリーンショット注釈キャンバス") }
    required init?(coder: NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { true }
    var imageRect: CGRect {
        let area = bounds.insetBy(dx: 32, dy: 32)
        let scale = min(area.width/document.size.width, area.height/document.size.height)
        let size = CGSize(width: document.size.width*scale, height: document.size.height*scale)
        return CGRect(x: bounds.midX-size.width/2, y: bounds.midY-size.height/2, width: size.width, height: size.height)
    }
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.setFill(); bounds.fill()
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -3), blur: 15, color: NSColor.black.withAlphaComponent(0.2).cgColor)
        context.setFillColor(NSColor.white.cgColor); context.fill(imageRect)
        context.restoreGState()
        context.saveGState()
        context.translateBy(x: imageRect.minX, y: imageRect.minY)
        context.scaleBy(x: imageRect.width/document.size.width, y: imageRect.height/document.size.height)
        context.clip(to: CGRect(origin: .zero, size: document.size))
        document.draw(in: context, draft: draft)
        context.restoreGState()
    }
    func imagePoint(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: max(0, min(document.size.width, (p.x-imageRect.minX)*document.size.width/imageRect.width)), y: max(0, min(document.size.height, (p.y-imageRect.minY)*document.size.height/imageRect.height)))
    }
    override func mouseDown(with event: NSEvent) {
        guard imageRect.contains(convert(event.locationInWindow, from: nil)) else { return }
        window?.makeFirstResponder(self)
        let p = imagePoint(event)
        if tool == .text {
            let alert = NSAlert(); alert.messageText = "文字を追加"; alert.addButton(withTitle: "追加"); alert.addButton(withTitle: "キャンセル")
            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 28))
            field.placeholderString = "伝えたいことを入力"; alert.accessoryView = field
            alert.window.initialFirstResponder = field
            if alert.runModal() == .alertFirstButtonReturn, !field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                document.add(Mark(tool: .text, start: p, end: p, text: field.stringValue, color: ink)); changed?(); needsDisplay = true
            }
        } else { draft = Mark(tool: tool, start: p, end: p, color: ink) }
    }
    override func mouseDragged(with event: NSEvent) { draft?.end = imagePoint(event); needsDisplay = true }
    override func mouseUp(with event: NSEvent) {
        if var mark = draft {
            mark.end = imagePoint(event)
            if hypot(mark.end.x-mark.start.x, mark.end.y-mark.start.y) > 3 { document.add(mark); changed?() }
        }
        draft = nil; needsDisplay = true
    }
    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { draft = nil; needsDisplay = true } else { super.keyDown(with: event) }
    }
}
