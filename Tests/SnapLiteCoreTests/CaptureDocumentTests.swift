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

    func testCounterAutoNumberingAndHighlightAndTextRendering() throws {
        let doc = CaptureDocument(image: fixture())
        XCTAssertEqual(doc.nextCounterNumber, 1)

        doc.add(Mark(tool: .counter, start: CGPoint(x: 25, y: 25), end: CGPoint(x: 25, y: 25)))
        XCTAssertEqual(doc.marks.last?.number, 1)
        XCTAssertEqual(doc.nextCounterNumber, 2)

        doc.add(Mark(tool: .counter, start: CGPoint(x: 60, y: 40), end: CGPoint(x: 60, y: 40)))
        XCTAssertEqual(doc.marks.last?.number, 2)
        XCTAssertEqual(doc.nextCounterNumber, 3)

        doc.undo()
        XCTAssertEqual(doc.nextCounterNumber, 2)

        doc.add(Mark(tool: .highlight, start: CGPoint(x: 10, y: 10), end: CGPoint(x: 80, y: 30), color: .systemYellow))
        doc.add(Mark(tool: .text, start: CGPoint(x: 20, y: 50), end: CGPoint(x: 20, y: 50), text: "Note"))
        let png = try XCTUnwrap(doc.png())
        XCTAssertFalse(png.isEmpty)
    }

    func testSelectHitTestMoveAndRemoveWithUndoRedo() throws {
        let doc = CaptureDocument(image: fixture())
        let arrow = Mark(tool: .arrow, start: CGPoint(x: 10, y: 10), end: CGPoint(x: 80, y: 10))
        doc.add(arrow)

        XCTAssertEqual(doc.hitTestMark(at: CGPoint(x: 45, y: 12))?.id, arrow.id)
        XCTAssertNil(doc.hitTestMark(at: CGPoint(x: 45, y: 60)))

        doc.moveMark(id: arrow.id, dx: 0, dy: 40)
        XCTAssertNil(doc.hitTestMark(at: CGPoint(x: 45, y: 12)))
        XCTAssertEqual(doc.hitTestMark(at: CGPoint(x: 45, y: 50))?.id, arrow.id)

        doc.undo()
        XCTAssertEqual(doc.hitTestMark(at: CGPoint(x: 45, y: 12))?.id, arrow.id)

        doc.removeMark(id: arrow.id)
        XCTAssertTrue(doc.marks.isEmpty)
        doc.undo()
        XCTAssertEqual(doc.marks.count, 1)
    }

    func testCropAndBackgroundOutputDimensionsAndUndo() throws {
        let doc = CaptureDocument(image: fixture())
        XCTAssertEqual(doc.outputSize, CGSize(width: 120, height: 80))

        doc.setCrop(CGRect(x: 10, y: 10, width: 60, height: 40))
        XCTAssertEqual(doc.outputSize, CGSize(width: 60, height: 40))

        doc.setBackground(BackgroundStyle(preset: .sunset, padding: 32, cornerRadius: 16, shadowEnabled: true))
        XCTAssertEqual(doc.outputSize, CGSize(width: 124, height: 104))

        let decoded = try XCTUnwrap(NSBitmapImageRep(data: XCTUnwrap(doc.png())))
        XCTAssertEqual(decoded.pixelsWide, 124)
        XCTAssertEqual(decoded.pixelsHigh, 104)

        doc.undo() // undo background
        XCTAssertEqual(doc.outputSize, CGSize(width: 60, height: 40))
        doc.undo() // undo crop
        XCTAssertEqual(doc.outputSize, CGSize(width: 120, height: 80))

        // Tiny crop below 16px should be ignored
        doc.setCrop(CGRect(x: 0, y: 0, width: 10, height: 10))
        XCTAssertNil(doc.cropRect)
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

    func testCanvasGeometryDocumentAndViewPointRoundTripWithCropAndPadding() {
        let visibleRect = CGRect(x: 20, y: 10, width: 100, height: 60)
        let padding: CGFloat = 20
        let outputSize = CGSize(width: 140, height: 100)
        let imageRect = CGRect(x: 100, y: 50, width: 280, height: 200)

        let docPoint = CGPoint(x: 70, y: 40)
        let viewPt = CanvasGeometry.viewPoint(
            from: docPoint,
            imageRect: imageRect,
            outputSize: outputSize,
            visibleRect: visibleRect,
            contentPadding: padding
        )
        let roundTrip = CanvasGeometry.documentPoint(
            from: viewPt,
            imageRect: imageRect,
            outputSize: outputSize,
            visibleRect: visibleRect,
            contentPadding: padding
        )
        XCTAssertEqual(roundTrip.x, docPoint.x, accuracy: 0.001)
        XCTAssertEqual(roundTrip.y, docPoint.y, accuracy: 0.001)
    }

    func testDemoFixtureProducesExpectedDimensionsAndPNG() throws {
        let doc = DemoFixture.makeDocument()
        XCTAssertEqual(doc.image.width, 1200)
        XCTAssertEqual(doc.image.height, 740)
        let png = try XCTUnwrap(doc.png())
        XCTAssertFalse(png.isEmpty)
    }
}
