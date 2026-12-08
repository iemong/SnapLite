import AppKit

public enum Tool: Int, CaseIterable, Sendable {
    case select
    case arrow
    case rectangle
    case highlight
    case counter
    case text
    case pixelate
    case crop

    public var title: String {
        switch self {
        case .select:
            return "選択"
        case .arrow:
            return "矢印"
        case .rectangle:
            return "枠"
        case .highlight:
            return "ハイライト"
        case .counter:
            return "番号"
        case .text:
            return "文字"
        case .pixelate:
            return "モザイク"
        case .crop:
            return "切り抜き"
        }
    }

    public var symbol: String {
        switch self {
        case .select:
            return "cursorarrow"
        case .arrow:
            return "arrow.up.right"
        case .rectangle:
            return "rectangle"
        case .highlight:
            return "highlighter"
        case .counter:
            return "1.circle.fill"
        case .text:
            return "textformat"
        case .pixelate:
            return "square.grid.3x3.fill"
        case .crop:
            return "crop"
        }
    }

    public var shortcutLabel: String {
        switch self {
        case .select:
            return "V"
        case .arrow:
            return "1"
        case .rectangle:
            return "2"
        case .highlight:
            return "3"
        case .counter:
            return "4"
        case .text:
            return "5"
        case .pixelate:
            return "6"
        case .crop:
            return "7"
        }
    }
}

public enum StrokeWidthPreset: Int, CaseIterable, Sendable {
    case small
    case medium
    case large

    public var title: String {
        switch self {
        case .small:
            return "S"
        case .medium:
            return "M"
        case .large:
            return "L"
        }
    }

    public var width: CGFloat {
        switch self {
        case .small:
            return 3
        case .medium:
            return 5
        case .large:
            return 9
        }
    }
}

public enum ColorPalette {
    public struct Swatch {
        public let name: String
        public let color: NSColor

        public init(name: String, color: NSColor) {
            self.name = name
            self.color = color
        }
    }

    public static let swatches: [Swatch] = [
        Swatch(name: "赤", color: NSColor(calibratedRed: 0.96, green: 0.26, blue: 0.21, alpha: 1)),
        Swatch(name: "オレンジ", color: NSColor(calibratedRed: 1.0, green: 0.58, blue: 0.0, alpha: 1)),
        Swatch(name: "黄", color: NSColor(calibratedRed: 1.0, green: 0.80, blue: 0.0, alpha: 1)),
        Swatch(name: "緑", color: NSColor(calibratedRed: 0.20, green: 0.78, blue: 0.35, alpha: 1)),
        Swatch(name: "青", color: NSColor(calibratedRed: 0.04, green: 0.52, blue: 1.0, alpha: 1)),
        Swatch(name: "黒", color: NSColor(calibratedRed: 0.12, green: 0.12, blue: 0.14, alpha: 1)),
    ]
}

public struct Mark {
    public let id: UUID
    public var tool: Tool
    public var start: CGPoint
    public var end: CGPoint
    public var text: String
    public var number: Int?
    public var color: NSColor
    public var strokeWidth: CGFloat

    public init(
        id: UUID = UUID(),
        tool: Tool,
        start: CGPoint,
        end: CGPoint,
        text: String = "",
        number: Int? = nil,
        color: NSColor = .systemRed,
        strokeWidth: CGFloat = 5
    ) {
        self.id = id
        self.tool = tool
        self.start = start
        self.end = end
        self.text = text
        self.number = number
        self.color = color
        self.strokeWidth = strokeWidth
    }

    public var rect: CGRect {
        CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
    }

    public var bounds: CGRect {
        switch tool {
        case .counter:
            return CGRect(x: start.x - 20, y: start.y - 20, width: 40, height: 40)
        case .text:
            let attributes: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 28, weight: .bold),
            ]
            let measured = (text as NSString).size(withAttributes: attributes)
            let width = max(48, measured.width + 20)
            let height = max(36, measured.height + 10)
            return CGRect(x: start.x - 10, y: start.y - 5, width: width, height: height)
        default:
            let margin = max(4, strokeWidth / 2)
            return rect.insetBy(dx: -margin, dy: -margin)
        }
    }

    public mutating func translate(dx: CGFloat, dy: CGFloat) {
        start.x += dx
        start.y += dy
        end.x += dx
        end.y += dy
    }

    public func hitTest(_ point: CGPoint, tolerance: CGFloat = 14) -> Bool {
        let threshold = max(tolerance, strokeWidth)
        switch tool {
        case .arrow:
            return Self.distanceFromPoint(point, toSegmentFrom: start, to: end) <= threshold
        case .rectangle:
            let r = rect
            if r.width < threshold * 2 || r.height < threshold * 2 {
                return r.insetBy(dx: -threshold, dy: -threshold).contains(point)
            }
            let outer = r.insetBy(dx: -threshold, dy: -threshold)
            let inner = r.insetBy(dx: threshold, dy: threshold)
            return outer.contains(point) && !inner.contains(point)
        case .highlight, .pixelate:
            return rect.insetBy(dx: -8, dy: -8).contains(point)
        case .counter:
            return hypot(point.x - start.x, point.y - start.y) <= 24
        case .text:
            return bounds.insetBy(dx: -8, dy: -8).contains(point)
        case .select, .crop:
            return false
        }
    }

    private static func distanceFromPoint(
        _ p: CGPoint,
        toSegmentFrom a: CGPoint,
        to b: CGPoint
    ) -> CGFloat {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else {
            return hypot(p.x - a.x, p.y - a.y)
        }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared))
        let proj = CGPoint(x: a.x + t * dx, y: a.y + t * dy)
        return hypot(p.x - proj.x, p.y - proj.y)
    }
}

public enum CanvasGeometry {
    public static func imageRect(
        in bounds: CGRect,
        imageSize: CGSize,
        inset: CGFloat = 32
    ) -> CGRect {
        let area = bounds.insetBy(dx: inset, dy: inset)
        guard area.width > 0, area.height > 0,
              imageSize.width > 0, imageSize.height > 0
        else {
            return .zero
        }
        let scale = min(area.width / imageSize.width, area.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(
            x: bounds.midX - size.width / 2,
            y: bounds.midY - size.height / 2,
            width: size.width,
            height: size.height
        )
    }

    public static func imagePoint(
        from viewPoint: CGPoint,
        imageRect: CGRect,
        imageSize: CGSize
    ) -> CGPoint {
        guard imageRect.width > 0, imageRect.height > 0,
              imageSize.width > 0, imageSize.height > 0
        else {
            return .zero
        }
        let rawX = (viewPoint.x - imageRect.minX) * imageSize.width / imageRect.width
        let rawY = (viewPoint.y - imageRect.minY) * imageSize.height / imageRect.height
        return CGPoint(
            x: max(0, min(imageSize.width, rawX)),
            y: max(0, min(imageSize.height, rawY))
        )
    }

    public static func documentPoint(
        from viewPoint: CGPoint,
        imageRect: CGRect,
        outputSize: CGSize,
        visibleRect: CGRect,
        contentPadding: CGFloat
    ) -> CGPoint {
        guard imageRect.width > 0, imageRect.height > 0,
              outputSize.width > 0, outputSize.height > 0
        else {
            return visibleRect.origin
        }
        let outPoint = imagePoint(from: viewPoint, imageRect: imageRect, imageSize: outputSize)
        let docX = outPoint.x - contentPadding + visibleRect.minX
        let docY = outPoint.y - contentPadding + visibleRect.minY
        return CGPoint(
            x: max(visibleRect.minX, min(visibleRect.maxX, docX)),
            y: max(visibleRect.minY, min(visibleRect.maxY, docY))
        )
    }

    public static func viewPoint(
        from documentPoint: CGPoint,
        imageRect: CGRect,
        outputSize: CGSize,
        visibleRect: CGRect,
        contentPadding: CGFloat
    ) -> CGPoint {
        guard imageRect.width > 0, imageRect.height > 0,
              outputSize.width > 0, outputSize.height > 0
        else {
            return .zero
        }
        let outX = documentPoint.x - visibleRect.minX + contentPadding
        let outY = documentPoint.y - visibleRect.minY + contentPadding
        return CGPoint(
            x: imageRect.minX + outX * imageRect.width / outputSize.width,
            y: imageRect.minY + outY * imageRect.height / outputSize.height
        )
    }
}
