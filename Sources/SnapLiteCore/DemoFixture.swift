import AppKit

public enum DemoFixture {
    public static func makeDocument() -> CaptureDocument {
        let width = 1200
        let height = 740
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)

        NSColor(calibratedRed: 0.96, green: 0.97, blue: 0.99, alpha: 1).setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()

        drawLabel("PROJECT / WEEKLY NOTES", at: NSPoint(x: 80, y: 640), size: 18, color: .darkGray)
        drawLabel("Less friction. More clarity.", at: NSPoint(x: 80, y: 545), size: 46, color: .black)
        drawLabel("Capture a moment. Make your point. Move on.", at: NSPoint(x: 80, y: 495), size: 24, color: .darkGray)

        NSColor.white.setFill()
        NSBezierPath(
            roundedRect: NSRect(x: 80, y: 160, width: 1040, height: 265),
            xRadius: 18,
            yRadius: 18
        ).fill()

        drawLabel("Ready for review", at: NSPoint(x: 115, y: 345), size: 30, color: .black)
        drawLabel("1. Screenshot     2. Annotate     3. Share", at: NSPoint(x: 115, y: 290), size: 23, color: .darkGray)
        drawLabel("contact@example.com", at: NSPoint(x: 115, y: 205), size: 24, color: .darkGray)
        drawLabel("日本語の文字認識も、すぐに。", at: NSPoint(x: 80, y: 85), size: 28, color: .darkGray)

        NSGraphicsContext.restoreGraphicsState()
        return CaptureDocument(image: context.makeImage()!)
    }

    private static func drawLabel(_ text: String, at point: NSPoint, size: CGFloat, color: NSColor) {
        (text as NSString).draw(
            at: point,
            withAttributes: [
                .font: NSFont.systemFont(ofSize: size, weight: .medium),
                .foregroundColor: color,
            ]
        )
    }
}
