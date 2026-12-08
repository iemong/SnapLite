import AppKit
import CoreImage

public struct DocumentSnapshot {
    public var marks: [Mark]
    public var cropRect: CGRect?
    public var background: BackgroundStyle

    public init(
        marks: [Mark] = [],
        cropRect: CGRect? = nil,
        background: BackgroundStyle = .none
    ) {
        self.marks = marks
        self.cropRect = cropRect
        self.background = background
    }
}

public final class CaptureDocument {
    private static let ciContext = CIContext()

    public let image: CGImage
    private var current = DocumentSnapshot()
    private var undoStack: [DocumentSnapshot] = []
    private var redoStack: [DocumentSnapshot] = []
    private var cachedPixelated: CGImage?
    private var didComputePixelated = false

    public var marks: [Mark] {
        current.marks
    }

    public var cropRect: CGRect? {
        current.cropRect
    }

    public var background: BackgroundStyle {
        current.background
    }

    public var fullBounds: CGRect {
        CGRect(origin: .zero, size: CGSize(width: image.width, height: image.height))
    }

    public var visibleRect: CGRect {
        current.cropRect ?? fullBounds
    }

    public var contentPadding: CGFloat {
        current.background.isEnabled ? current.background.padding : 0
    }

    public var outputSize: CGSize {
        CGSize(
            width: visibleRect.width + contentPadding * 2,
            height: visibleRect.height + contentPadding * 2
        )
    }

    public var size: CGSize {
        outputSize
    }

    public var canUndo: Bool {
        !undoStack.isEmpty
    }

    public var canRedo: Bool {
        !redoStack.isEmpty
    }

    public var nextCounterNumber: Int {
        let maxExisting = current.marks
            .filter { $0.tool == .counter }
            .compactMap(\.number)
            .max() ?? 0
        return maxExisting + 1
    }

    public init(image: CGImage) {
        self.image = image
    }

    private func recordSnapshot() {
        undoStack.append(current)
        redoStack.removeAll()
    }

    public func add(_ mark: Mark) {
        var normalized = mark
        if normalized.tool == .counter, normalized.number == nil {
            normalized.number = nextCounterNumber
        }
        recordSnapshot()
        current.marks.append(normalized)
    }

    public func removeMark(id: UUID) {
        guard let index = current.marks.firstIndex(where: { $0.id == id }) else {
            return
        }
        recordSnapshot()
        current.marks.remove(at: index)
    }

    public func moveMark(id: UUID, dx: CGFloat, dy: CGFloat) {
        guard dx != 0 || dy != 0,
              let index = current.marks.firstIndex(where: { $0.id == id })
        else {
            return
        }
        recordSnapshot()
        current.marks[index].translate(dx: dx, dy: dy)
    }

    public func hitTestMark(at documentPoint: CGPoint) -> Mark? {
        for mark in current.marks.reversed() {
            if mark.hitTest(documentPoint) {
                return mark
            }
        }
        return nil
    }

    public func setCrop(_ rect: CGRect?) {
        if let rect {
            let clamped = rect.intersection(fullBounds).integral
            guard clamped.width >= 16, clamped.height >= 16 else {
                return
            }
            guard clamped != current.cropRect else {
                return
            }
            recordSnapshot()
            current.cropRect = clamped
        } else {
            guard current.cropRect != nil else {
                return
            }
            recordSnapshot()
            current.cropRect = nil
        }
    }

    public func setBackground(_ style: BackgroundStyle) {
        guard style != current.background else {
            return
        }
        recordSnapshot()
        current.background = style
    }

    public func undo() {
        guard let previous = undoStack.popLast() else {
            return
        }
        redoStack.append(current)
        current = previous
    }

    public func redo() {
        guard let next = redoStack.popLast() else {
            return
        }
        undoStack.append(current)
        current = next
    }

    public func draw(
        in context: CGContext,
        draft: Mark? = nil,
        selectedMarkID: UUID? = nil,
        movingOffset: CGSize = .zero
    ) {
        let totalBounds = CGRect(origin: .zero, size: outputSize)
        let padding = contentPadding
        let visible = visibleRect
        let contentFrame = CGRect(
            x: padding,
            y: padding,
            width: visible.width,
            height: visible.height
        )

        if current.background.isEnabled {
            drawBackground(in: context, bounds: totalBounds, style: current.background)
            if current.background.shadowEnabled {
                drawContentShadow(
                    in: context,
                    frame: contentFrame,
                    cornerRadius: current.background.cornerRadius
                )
            }
        }

        context.saveGState()
        if current.background.isEnabled && current.background.cornerRadius > 0 {
            let clipPath = CGPath(
                roundedRect: contentFrame,
                cornerWidth: current.background.cornerRadius,
                cornerHeight: current.background.cornerRadius,
                transform: nil
            )
            context.addPath(clipPath)
            context.clip()
        } else {
            context.clip(to: contentFrame)
        }

        context.translateBy(x: padding - visible.minX, y: padding - visible.minY)
        context.draw(image, in: fullBounds)

        let rawMarks = current.marks + (draft.map { [$0] } ?? [])
        let resolvedMarks: [Mark] = rawMarks.map { mark in
            guard mark.id == selectedMarkID, movingOffset != .zero else {
                return mark
            }
            var moved = mark
            moved.translate(dx: movingOffset.width, dy: movingOffset.height)
            return moved
        }

        // 1. Pixelate redactions on base image pixels
        let pixelateMarks = resolvedMarks.filter { $0.tool == .pixelate }
        if !pixelateMarks.isEmpty {
            let redacted = pixelatedImage()
            for mark in pixelateMarks {
                context.saveGState()
                context.clip(to: mark.rect)
                if let redacted {
                    context.draw(redacted, in: fullBounds)
                } else {
                    context.setFillColor(NSColor.black.cgColor)
                    context.fill(mark.rect)
                }
                context.restoreGState()
            }
        }

        // 2. Highlight strokes under foreground marks
        for mark in resolvedMarks where mark.tool == .highlight {
            drawHighlight(mark, in: context)
        }

        // 3. Vector annotations, counters, and text
        for mark in resolvedMarks where mark.tool != .pixelate && mark.tool != .highlight {
            drawForegroundMark(mark, in: context)
        }

        // 4. Selection outline (interactive canvas only)
        if let selectedMarkID,
           let selected = resolvedMarks.first(where: { $0.id == selectedMarkID })
        {
            drawSelectionOutline(for: selected, in: context)
        }

        context.restoreGState()
    }

    public func rendered() -> CGImage? {
        let width = max(1, Int(round(outputSize.width)))
        let height = max(1, Int(round(outputSize.height)))
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else {
            return nil
        }
        draw(in: context)
        return context.makeImage()
    }

    public func png() -> Data? {
        guard let renderedImage = rendered() else {
            return nil
        }
        return NSBitmapImageRep(cgImage: renderedImage).representation(using: .png, properties: [:])
    }

    private func pixelatedImage() -> CGImage? {
        if !didComputePixelated {
            didComputePixelated = true
            let source = CIImage(cgImage: image)
            let filtered = source
                .clampedToExtent()
                .applyingFilter("CIPixellate", parameters: [kCIInputScaleKey: 18])
            cachedPixelated = Self.ciContext.createCGImage(filtered, from: source.extent)
        }
        return cachedPixelated
    }

    private func drawBackground(in context: CGContext, bounds: CGRect, style: BackgroundStyle) {
        let colors = style.preset.gradientColors.map(\.cgColor)
        guard !colors.isEmpty,
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let gradient = CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: nil)
        else {
            return
        }
        context.saveGState()
        context.clip(to: bounds)
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: bounds.minX, y: bounds.maxY),
            end: CGPoint(x: bounds.maxX, y: bounds.minY),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )
        context.restoreGState()
    }

    private func drawContentShadow(in context: CGContext, frame: CGRect, cornerRadius: CGFloat) {
        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: -14),
            blur: 32,
            color: NSColor.black.withAlphaComponent(0.32).cgColor
        )
        let path = CGPath(
            roundedRect: frame,
            cornerWidth: cornerRadius,
            cornerHeight: cornerRadius,
            transform: nil
        )
        context.addPath(path)
        context.setFillColor(NSColor.white.cgColor)
        context.fillPath()
        context.restoreGState()
    }

    private func drawHighlight(_ mark: Mark, in context: CGContext) {
        let rect = mark.rect
        guard rect.width > 0, rect.height > 0 else {
            return
        }
        context.saveGState()
        context.setFillColor(mark.color.withAlphaComponent(0.32).cgColor)
        let path = CGPath(roundedRect: rect, cornerWidth: 6, cornerHeight: 6, transform: nil)
        context.addPath(path)
        context.fillPath()
        context.restoreGState()
    }

    private func drawForegroundMark(_ mark: Mark, in context: CGContext) {
        context.saveGState()
        context.setStrokeColor(mark.color.cgColor)
        context.setFillColor(mark.color.cgColor)
        context.setLineWidth(mark.strokeWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        switch mark.tool {
        case .arrow:
            drawArrow(mark, in: context)
        case .rectangle:
            let path = CGPath(roundedRect: mark.rect, cornerWidth: 4, cornerHeight: 4, transform: nil)
            context.addPath(path)
            context.strokePath()
        case .counter:
            drawCounter(mark, in: context)
        case .text:
            drawText(mark, in: context)
        case .select, .highlight, .pixelate, .crop:
            break
        }
        context.restoreGState()
    }

    private func drawArrow(_ mark: Mark, in context: CGContext) {
        context.move(to: mark.start)
        context.addLine(to: mark.end)
        context.strokePath()

        let distance = hypot(mark.end.x - mark.start.x, mark.end.y - mark.start.y)
        let angle = atan2(mark.end.y - mark.start.y, mark.end.x - mark.start.x)
        let headLength = min(max(14, mark.strokeWidth * 4.2), distance * 0.45)
        guard headLength > 2 else {
            return
        }
        context.move(to: mark.end)
        context.addLine(
            to: CGPoint(
                x: mark.end.x - headLength * cos(angle - 0.48),
                y: mark.end.y - headLength * sin(angle - 0.48)
            )
        )
        context.addLine(
            to: CGPoint(
                x: mark.end.x - headLength * cos(angle + 0.48),
                y: mark.end.y - headLength * sin(angle + 0.48)
            )
        )
        context.closePath()
        context.fillPath()
    }

    private func drawCounter(_ mark: Mark, in context: CGContext) {
        let radius: CGFloat = 18
        let circleRect = CGRect(
            x: mark.start.x - radius,
            y: mark.start.y - radius,
            width: radius * 2,
            height: radius * 2
        )

        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: -2),
            blur: 6,
            color: NSColor.black.withAlphaComponent(0.28).cgColor
        )
        context.setFillColor(mark.color.cgColor)
        context.fillEllipse(in: circleRect)
        context.restoreGState()

        context.setStrokeColor(NSColor.white.cgColor)
        context.setLineWidth(2.5)
        context.strokeEllipse(in: circleRect)

        let label = "\(mark.number ?? 1)" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 19, weight: .bold),
            .foregroundColor: Self.contrastingTextColor(on: mark.color),
        ]
        let textSize = label.size(withAttributes: attributes)
        let drawPoint = CGPoint(
            x: mark.start.x - textSize.width / 2,
            y: mark.start.y - textSize.height / 2
        )
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        label.draw(at: drawPoint, withAttributes: attributes)
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawText(_ mark: Mark, in context: CGContext) {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 28, weight: .bold),
            .foregroundColor: Self.contrastingTextColor(on: mark.color),
        ]
        let nsText = mark.text as NSString
        let textSize = nsText.size(withAttributes: attributes)
        let pillRect = CGRect(
            x: mark.start.x - 10,
            y: mark.start.y - 5,
            width: textSize.width + 20,
            height: textSize.height + 10
        )

        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: -2),
            blur: 6,
            color: NSColor.black.withAlphaComponent(0.22).cgColor
        )
        context.setFillColor(mark.color.withAlphaComponent(0.94).cgColor)
        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: 8, cornerHeight: 8, transform: nil)
        context.addPath(pillPath)
        context.fillPath()
        context.restoreGState()

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        nsText.draw(at: mark.start, withAttributes: attributes)
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawSelectionOutline(for mark: Mark, in context: CGContext) {
        let outline = mark.bounds.insetBy(dx: -4, dy: -4)
        context.saveGState()
        context.setStrokeColor(NSColor.systemBlue.cgColor)
        context.setLineWidth(2)
        context.setLineDash(phase: 0, lengths: [6, 4])
        context.stroke(outline)

        context.setLineDash(phase: 0, lengths: [])
        let corners = [
            CGPoint(x: outline.minX, y: outline.minY),
            CGPoint(x: outline.maxX, y: outline.minY),
            CGPoint(x: outline.minX, y: outline.maxY),
            CGPoint(x: outline.maxX, y: outline.maxY),
        ]
        for corner in corners {
            let dot = CGRect(x: corner.x - 4, y: corner.y - 4, width: 8, height: 8)
            context.setFillColor(NSColor.white.cgColor)
            context.fillEllipse(in: dot)
            context.strokeEllipse(in: dot)
        }
        context.restoreGState()
    }

    private static func contrastingTextColor(on background: NSColor) -> NSColor {
        guard let rgb = background.usingColorSpace(.sRGB) else {
            return .white
        }
        let luminance = 0.2126 * rgb.redComponent + 0.7152 * rgb.greenComponent + 0.0722 * rgb.blueComponent
        return luminance > 0.72 ? .black : .white
    }
}
