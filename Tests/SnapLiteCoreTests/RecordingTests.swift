import XCTest
@testable import SnapLiteCore

final class RecordingTests: XCTestCase {
    func testRecordingRegionConvertsDisplayOriginsAndRetinaScale() {
        let left = RecordingRegion(
            displayID: 2,
            screenFrame: CGRect(x: -1440, y: 300, width: 1440, height: 900),
            rect: CGRect(x: -1340, y: 500, width: 401, height: 301),
            scale: 2
        )
        XCTAssertEqual(left.sourceRect, CGRect(x: 100, y: 399, width: 401, height: 301))
        XCTAssertEqual(left.outputSize, CGSize(width: 802, height: 602))

        let above = RecordingRegion(
            displayID: 3,
            screenFrame: CGRect(x: 0, y: 1080, width: 1920, height: 1080),
            rect: CGRect(x: 30, y: 1500, width: 101, height: 99),
            scale: 1
        )
        XCTAssertEqual(above.sourceRect, CGRect(x: 30, y: 561, width: 101, height: 99))
        XCTAssertEqual(above.outputSize, CGSize(width: 100, height: 98))
    }

    func testRecordingResolutionStaysWithinEncoderLimit() {
        let region = RecordingRegion(
            displayID: 1,
            screenFrame: CGRect(x: 0, y: 0, width: 6000, height: 4000),
            rect: CGRect(x: 0, y: 0, width: 6000, height: 4000),
            scale: 2
        )
        XCTAssertEqual(region.outputSize.width, 4096)
        XCTAssertLessThanOrEqual(region.outputSize.height, 4096)
        XCTAssertEqual(Int(region.outputSize.height) % 2, 0)
        XCTAssertEqual(RecordingRegion.minimumSelectionSize, 32)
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
