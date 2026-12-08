import AppKit
import XCTest
@testable import SnapLiteCore

final class CaptureDocumentTests: XCTestCase {
    private func fixture() -> CGImage {
        let context = CGContext(
            data: nil,
            width: 120,
            height: 80,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(NSColor.white.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 120, height: 80))
        for x in stride(from: 0, to: 120, by: 4) {
            context.setFillColor(NSColor.black.cgColor)
            context.fill(CGRect(x: x, y: 0, width: 2, height: 80))
        }
        return context.makeImage()!
    }

    func testExportPreservesPixelsAndFlattensAnnotations() throws {
        let doc = CaptureDocument(image: fixture())
        let before = try XCTUnwrap(doc.png())

        doc.add(Mark(tool: .arrow, start: CGPoint(x: 10, y: 10), end: CGPoint(x: 90, y: 60)))
        let after = try XCTUnwrap(doc.png())
        XCTAssertNotEqual(before, after)

        let decoded = try XCTUnwrap(NSBitmapImageRep(data: after))
        XCTAssertEqual(decoded.pixelsWide, 120)
        XCTAssertEqual(decoded.pixelsHigh, 80)

        doc.undo()
        XCTAssertEqual(doc.png(), before)
        doc.redo()
        XCTAssertEqual(doc.png(), after)

        doc.undo()
        doc.add(Mark(tool: .rectangle, start: .zero, end: CGPoint(x: 50, y: 50)))
        XCTAssertFalse(doc.canRedo)
    }

    func testUndoAndRedoOnEmptyDocumentAreSafeNoOps() {
        let doc = CaptureDocument(image: fixture())
        XCTAssertFalse(doc.canUndo)
        XCTAssertFalse(doc.canRedo)
        doc.undo()
        doc.redo()
        XCTAssertTrue(doc.marks.isEmpty)
        XCTAssertFalse(doc.canUndo)
        XCTAssertFalse(doc.canRedo)
    }

    func testPixelationChangesOnlySelectedRegion() throws {
        let doc = CaptureDocument(image: fixture())
        let before = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(doc.png())))
        doc.add(Mark(tool: .pixelate, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 60, y: 80)))
        let after = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(doc.png())))

        XCTAssertNotEqual(before.colorAt(x: 10, y: 40), after.colorAt(x: 10, y: 40))
        XCTAssertEqual(before.colorAt(x: 100, y: 40), after.colorAt(x: 100, y: 40))
    }

    func testCanvasGeometryHandlesZeroAndTinyBoundsAndClampsPoints() {
        XCTAssertEqual(
            CanvasGeometry.imageRect(in: CGRect(x: 0, y: 0, width: 40, height: 40), imageSize: CGSize(width: 100, height: 100)),
            .zero
        )
        XCTAssertEqual(
            CanvasGeometry.imageRect(in: CGRect(x: 0, y: 0, width: 400, height: 300), imageSize: .zero),
            .zero
        )

        let rect = CanvasGeometry.imageRect(
            in: CGRect(x: 0, y: 0, width: 264, height: 264),
            imageSize: CGSize(width: 400, height: 200),
            inset: 32
        )
        XCTAssertEqual(rect, CGRect(x: 32, y: 82, width: 200, height: 100))

        let clamped = CanvasGeometry.imagePoint(
            from: CGPoint(x: 999, y: -50),
            imageRect: rect,
            imageSize: CGSize(width: 400, height: 200)
        )
        XCTAssertEqual(clamped, CGPoint(x: 400, y: 0))

        XCTAssertEqual(
            CanvasGeometry.imagePoint(from: CGPoint(x: 10, y: 10), imageRect: .zero, imageSize: CGSize(width: 400, height: 200)),
            .zero
        )
    }

    func testDemoFixtureProducesExpectedDimensionsAndPNG() throws {
        let doc = DemoFixture.makeDocument()
        XCTAssertEqual(doc.image.width, 1200)
        XCTAssertEqual(doc.image.height, 740)
        let png = try XCTUnwrap(doc.png())
        XCTAssertFalse(png.isEmpty)
    }
}
