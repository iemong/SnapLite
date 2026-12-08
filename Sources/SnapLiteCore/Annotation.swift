import AppKit

public enum Tool: Int, CaseIterable, Sendable {
    case arrow
    case rectangle
    case text
    case pixelate

    public var title: String {
        switch self {
        case .arrow:
            return "矢印"
        case .rectangle:
            return "枠"
        case .text:
            return "文字"
        case .pixelate:
            return "モザイク"
        }
    }

    public var symbol: String {
        switch self {
        case .arrow:
            return "arrow.up.right"
        case .rectangle:
            return "rectangle"
        case .text:
            return "textformat"
        case .pixelate:
            return "square.grid.3x3.fill"
        }
    }
}

public struct Mark {
    public var tool: Tool
    public var start: CGPoint
    public var end: CGPoint
    public var text: String
    public var color: NSColor

    public init(
        tool: Tool,
        start: CGPoint,
        end: CGPoint,
        text: String = "",
        color: NSColor = .systemRed
    ) {
        self.tool = tool
        self.start = start
        self.end = end
        self.text = text
        self.color = color
    }

    public var rect: CGRect {
        CGRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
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
}
