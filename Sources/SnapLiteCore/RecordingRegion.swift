import CoreGraphics

public struct RecordingRegion: Equatable, Sendable {
    public static let minimumSelectionSize: CGFloat = 32

    public let displayID: CGDirectDisplayID
    public let screenFrame: CGRect
    public let rect: CGRect // AppKit global coordinates, bottom-left origin.
    public let scale: CGFloat

    public init(
        displayID: CGDirectDisplayID,
        screenFrame: CGRect,
        rect: CGRect,
        scale: CGFloat
    ) {
        self.displayID = displayID
        self.screenFrame = screenFrame
        self.rect = rect
        self.scale = scale
    }

    public var sourceRect: CGRect {
        CGRect(
            x: rect.minX - screenFrame.minX,
            y: screenFrame.maxY - rect.maxY,
            width: rect.width,
            height: rect.height
        )
    }

    public var outputSize: CGSize {
        let maxSide = max(rect.width, rect.height)
        guard maxSide > 0 else {
            return .zero
        }
        let factor = min(scale, 4096 / maxSide)
        return CGSize(
            width: max(2, floor(rect.width * factor / 2) * 2),
            height: max(2, floor(rect.height * factor / 2) * 2)
        )
    }
}
