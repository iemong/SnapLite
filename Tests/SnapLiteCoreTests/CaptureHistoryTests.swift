import AppKit
import XCTest
@testable import SnapLiteCore

final class CaptureHistoryTests: XCTestCase {
    private func makeImage(width: Int = 80, height: Int = 60) -> CGImage {
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(NSColor.systemBlue.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    func testRecordsLoadsEvictsOldEntriesAndClears() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnapLiteHistoryTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let store = CaptureHistoryStore(directory: directory, maxEntries: 2)
        XCTAssertTrue(store.entries().isEmpty)

        let first = try store.record(document: CaptureDocument(image: makeImage(width: 40, height: 30)))
        let second = try store.record(document: CaptureDocument(image: makeImage(width: 60, height: 40)))
        let third = try store.record(document: CaptureDocument(image: makeImage(width: 80, height: 50)))

        let current = store.entries()
        XCTAssertEqual(current.count, 2)
        XCTAssertEqual(current.map(\.id), [third.id, second.id])
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent(first.filename).path))

        let loaded = try XCTUnwrap(store.loadDocument(for: third))
        XCTAssertEqual(loaded.image.width, 80)
        XCTAssertEqual(loaded.image.height, 50)

        try store.clear()
        XCTAssertTrue(store.entries().isEmpty)
    }
}
