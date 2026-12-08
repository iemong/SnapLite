import XCTest
import AppKit
@testable import SnapLite
final class SnapLiteTests: XCTestCase {
    func fixture() -> CGImage {
        let context = CGContext(data: nil, width: 120, height: 80, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(NSColor.white.cgColor); context.fill(CGRect(x: 0, y: 0, width: 120, height: 80))
        for x in stride(from: 0, to: 120, by: 4) { context.setFillColor(NSColor.black.cgColor); context.fill(CGRect(x: x, y: 0, width: 2, height: 80)) }
        return context.makeImage()!
    }
    func testExportPreservesPixelsAndFlattensAnnotations() throws {
        let doc = CaptureDocument(image: fixture())
        let before = try XCTUnwrap(doc.png())
        doc.add(Mark(tool: .arrow, start: CGPoint(x: 10, y: 10), end: CGPoint(x: 90, y: 60)))
        let after = try XCTUnwrap(doc.png())
        XCTAssertNotEqual(before, after)
        let decoded = try XCTUnwrap(NSBitmapImageRep(data: after))
        XCTAssertEqual(decoded.pixelsWide, 120); XCTAssertEqual(decoded.pixelsHigh, 80)
        doc.undo(); XCTAssertEqual(doc.png(), before)
        doc.redo(); XCTAssertEqual(doc.png(), after)
        doc.undo(); doc.add(Mark(tool: .rectangle, start: .zero, end: CGPoint(x: 50, y: 50)))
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
    func testGeminiRequestKeepsKeyOutOfURLAndSendsPNG() throws {
        let request = try OCRService.makeRequest(png: Data([1,2,3]), key: "test-placeholder", model: "gemini-2.5-flash")
        XCTAssertFalse(request.url!.absoluteString.contains("test-placeholder"))
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-goog-api-key"), "test-placeholder")
        let root = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as! [String: Any]
        XCTAssertNotNil(root["contents"]); XCTAssertNotNil(root["systemInstruction"])
        XCTAssertThrowsError(try OCRService.makeRequest(png: Data(), key: "", model: "gemini-2.5-flash"))
        XCTAssertThrowsError(try OCRService.makeRequest(png: Data(), key: "x", model: "../bad?key=x"))
    }
    func testGeminiErrorsAndTruncatedResultsDoNotBecomeOCRText() throws {
        XCTAssertThrowsError(try OCRService.parse(Data(), status: 429))
        XCTAssertThrowsError(try OCRService.parse(Data("{\"candidates\":[]}".utf8), status: 200))
        let truncated = Data("{\"candidates\":[{\"finishReason\":\"MAX_TOKENS\",\"content\":{\"parts\":[{\"text\":\"partial\"}]}}]}".utf8)
        XCTAssertThrowsError(try OCRService.parse(truncated, status: 200))
        let ok = Data("{\"candidates\":[{\"finishReason\":\"STOP\",\"content\":{\"parts\":[{\"thought\":true,\"text\":\"hidden\"},{\"text\":\"日本語\\nHello\"}]}}]}".utf8)
        XCTAssertEqual(try OCRService.parse(ok, status: 200), "日本語\nHello")
    }
    func testRecordingRegionConvertsDisplayOriginsAndRetinaScale() {
        let left = RecordingRegion(displayID: 2, screenFrame: CGRect(x: -1440, y: 300, width: 1440, height: 900), rect: CGRect(x: -1340, y: 500, width: 401, height: 301), scale: 2)
        XCTAssertEqual(left.sourceRect, CGRect(x: 100, y: 399, width: 401, height: 301))
        XCTAssertEqual(left.outputSize, CGSize(width: 802, height: 602))
        let above = RecordingRegion(displayID: 3, screenFrame: CGRect(x: 0, y: 1080, width: 1920, height: 1080), rect: CGRect(x: 30, y: 1500, width: 101, height: 99), scale: 1)
        XCTAssertEqual(above.sourceRect, CGRect(x: 30, y: 561, width: 101, height: 99))
        XCTAssertEqual(above.outputSize, CGSize(width: 100, height: 98))
    }
    func testRecordingResolutionStaysWithinEncoderLimit() {
        let region = RecordingRegion(displayID: 1, screenFrame: CGRect(x: 0, y: 0, width: 6000, height: 4000), rect: CGRect(x: 0, y: 0, width: 6000, height: 4000), scale: 2)
        XCTAssertEqual(region.outputSize.width, 4096)
        XCTAssertLessThanOrEqual(region.outputSize.height, 4096)
        XCTAssertEqual(Int(region.outputSize.height) % 2, 0)
    }
    func testRecordingSaveReplacesChosenDestinationAndCleansTemporary() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = directory.appendingPathComponent("source.mp4")
        let destination = directory.appendingPathComponent("destination.mp4")
        try Data("old".utf8).write(to: destination)
        try Data("new recording".utf8).write(to: source)
        try RecordingFile.save(source, to: destination)
        XCTAssertEqual(try Data(contentsOf: destination), Data("new recording".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: source.path))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), ["destination.mp4"])
    }
}
