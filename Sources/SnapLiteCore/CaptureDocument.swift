import AppKit
import CoreImage

public final class CaptureDocument {
    private static let ciContext = CIContext()

    public let image: CGImage
    public private(set) var marks: [Mark] = []
    private var undone: [Mark] = []
    private var cachedPixelated: CGImage?
    private var didComputePixelated = false

    public var size: CGSize {
        CGSize(width: image.width, height: image.height)
    }

    public var canUndo: Bool {
        !marks.isEmpty
    }

    public var canRedo: Bool {
        !undone.isEmpty
    }

    public init(image: CGImage) {
        self.image = image
    }

    public func add(_ mark: Mark) {
        marks.append(mark)
        undone.removeAll()
    }

    public func undo() {
        if let mark = marks.popLast() {
            undone.append(mark)
        }
    }

    public func redo() {
        if let mark = undone.popLast() {
            marks.append(mark)
        }
    }

    public func draw(in context: CGContext, draft: Mark? = nil) {
        let bounds = CGRect(origin: .zero, size: size)
        context.draw(image, in: bounds)

        // Redaction is applied to the base pixels, then annotations are rendered on top.
        let allMarks = marks + (draft.map { [$0] } ?? [])
        let pixelateMarks = allMarks.filter { $0.tool == .pixelate }
        if !pixelateMarks.isEmpty {
            let redacted = pixelatedImage()
            for mark in pixelateMarks {
                context.saveGState()
                context.clip(to: mark.rect)
                if let redacted {
                    context.draw(redacted, in: bounds)
                } else {
                    context.setFillColor(NSColor.black.cgColor)
                    context.fill(mark.rect)
                }
                context.restoreGState()
            }
        }

        for mark in allMarks where mark.tool != .pixelate {
            context.saveGState()
            context.setStrokeColor(mark.color.cgColor)
            context.setFillColor(mark.color.cgColor)
            context.setLineWidth(5)
            context.setLineCap(.round)
            switch mark.tool {
            case .arrow:
                drawArrow(mark, in: context)
            case .rectangle:
                context.stroke(mark.rect)
            case .text:
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
                (mark.text as NSString).draw(
                    at: mark.start,
                    withAttributes: [
                        .font: NSFont.systemFont(ofSize: 30, weight: .semibold),
                        .foregroundColor: mark.color,
                    ]
                )
                NSGraphicsContext.restoreGraphicsState()
            case .pixelate:
                break
            }
            context.restoreGState()
        }
    }

    public func rendered() -> CGImage? {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil,
                  width: image.width,
                  height: image.height,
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

    private func drawArrow(_ mark: Mark, in context: CGContext) {
        context.move(to: mark.start)
        context.addLine(to: mark.end)
        context.strokePath()

        let angle = atan2(mark.end.y - mark.start.y, mark.end.x - mark.start.x)
        let length = min(22, hypot(mark.end.x - mark.start.x, mark.end.y - mark.start.y) * 0.4)
        context.move(to: mark.end)
        context.addLine(
            to: CGPoint(
                x: mark.end.x - length * cos(angle - 0.5),
                y: mark.end.y - length * sin(angle - 0.5)
            )
        )
        context.addLine(
            to: CGPoint(
                x: mark.end.x - length * cos(angle + 0.5),
                y: mark.end.y - length * sin(angle + 0.5)
            )
        )
        context.closePath()
        context.fillPath()
    }
}
