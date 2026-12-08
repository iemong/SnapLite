import AppKit
import XCTest
@testable import SnapLiteCore

final class AnnotationSpecTests: XCTestCase {
    private func makeDocument(width: Int = 200, height: Int = 100) -> CaptureDocument {
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(NSColor.white.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return CaptureDocument(image: context.makeImage()!)
    }

    func testAppliesTopLeftPixelOperationsCropAndBackground() throws {
        let doc = makeDocument(width: 200, height: 100)
        let spec = AnnotationSpec(
            origin: .topLeft,
            units: .pixels,
            crop: .init(x: 20, y: 10, width: 160, height: 80),
            background: .init(preset: "ocean", padding: 32, cornerRadius: 12, shadow: true),
            annotations: [
                .init(kind: "rect", x: 30, y: 20, width: 50, height: 30, color: "blue", strokeWidth: 4),
                .init(kind: "arrow", from: .init(x: 10, y: 10), to: .init(x: 40, y: 25), color: "#FF5500"),
                .init(kind: "highlight", x: 30, y: 55, width: 80, height: 20),
                .init(kind: "counter", x: 25, y: 25, color: "red"),
                .init(kind: "text", x: 40, y: 60, text: "Check", color: "green"),
                .init(kind: "pixelate", x: 100, y: 20, width: 40, height: 20),
            ]
        )

        try spec.apply(to: doc)

        XCTAssertEqual(doc.marks.count, 6)
        // Top-left rect (30, 20, 50, 30) in height 100 -> bottom-left y = 100 - 20 - 30 = 50
        XCTAssertEqual(doc.marks[0].rect, CGRect(x: 30, y: 50, width: 50, height: 30))
        // Arrow top-left (10, 10) -> (10, 90)
        XCTAssertEqual(doc.marks[1].start, CGPoint(x: 10, y: 90))
        XCTAssertEqual(doc.marks[1].end, CGPoint(x: 40, y: 75))
        // Counter auto-numbered 1
        XCTAssertEqual(doc.marks[3].number, 1)
        // Crop (20, 10, 160, 80) + Ocean padding 32*2 -> 224x144
        XCTAssertEqual(doc.cropRect, CGRect(x: 20, y: 10, width: 160, height: 80))
        XCTAssertEqual(doc.background.preset, .ocean)
        XCTAssertEqual(doc.outputSize, CGSize(width: 224, height: 144))
    }

    func testAppliesNormalizedCoordinates() throws {
        let doc = makeDocument(width: 400, height: 200)
        let spec = AnnotationSpec(
            origin: .topLeft,
            units: .normalized,
            annotations: [
                .init(kind: "rect", x: 0.25, y: 0.25, width: 0.5, height: 0.5),
            ]
        )

        try spec.apply(to: doc)
        XCTAssertEqual(doc.marks[0].rect, CGRect(x: 100, y: 50, width: 200, height: 100))
    }

    func testRejectsInvalidKindColorAndMissingCoordinates() {
        let doc = makeDocument()
        XCTAssertThrowsError(try AnnotationSpec(annotations: [.init(kind: "freehand")]).apply(to: doc))
        XCTAssertThrowsError(try AnnotationSpec(annotations: [.init(kind: "rect", x: 10, y: 10)]).apply(to: doc))
        XCTAssertThrowsError(try AnnotationSpec(annotations: [.init(kind: "text", x: 10, y: 10, text: "   ")]).apply(to: doc))
        XCTAssertThrowsError(try AnnotationSpec.parseColor("not-a-color"))
        XCTAssertThrowsError(try AnnotationSpec(background: .init(preset: "unknown")).apply(to: doc))
    }

    func testSchemasAreValidJSON() throws {
        let schemaData = Data(AnnotationSpec.jsonSchema().utf8)
        let schemaObject = try JSONSerialization.jsonObject(with: schemaData) as? [String: Any]
        XCTAssertEqual(schemaObject?["title"] as? String, "SnapLiteAnnotationSpec")

        let toolsData = Data(AnnotationSpec.anthropicToolDefinitions().utf8)
        let tools = try JSONSerialization.jsonObject(with: toolsData) as? [[String: Any]]
        XCTAssertEqual(tools?.map { $0["name"] as? String }, [
            "snaplite_inspect",
            "snaplite_annotate",
            "snaplite_brief",
        ])
    }
}
