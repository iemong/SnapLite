import XCTest
@testable import SnapLiteCore

final class LaunchModeTests: XCTestCase {
    func testParsesAllSupportedFlags() throws {
        XCTAssertEqual(try LaunchMode.parse(arguments: ["SnapLite"]), .normal)
        XCTAssertEqual(try LaunchMode.parse(arguments: ["SnapLite", "--demo"]), .demo)
        XCTAssertEqual(
            try LaunchMode.parse(arguments: ["SnapLite", "--self-check", "/tmp/out"]),
            .selfCheck(directory: URL(fileURLWithPath: "/tmp/out"), touchGeneralPasteboard: false)
        )
        XCTAssertEqual(
            try LaunchMode.parse(arguments: ["SnapLite", "--self-check", "/tmp/out", "--touch-clipboard"]),
            .selfCheck(directory: URL(fileURLWithPath: "/tmp/out"), touchGeneralPasteboard: true)
        )
        XCTAssertEqual(
            try LaunchMode.parse(arguments: ["SnapLite", "--recording-check", "/tmp/rec"]),
            .recordingCheck(directory: URL(fileURLWithPath: "/tmp/rec"))
        )
        XCTAssertEqual(
            try LaunchMode.parse(arguments: ["SnapLite", "--recording-fixture", "/tmp/fix"]),
            .recordingFixture(directory: URL(fileURLWithPath: "/tmp/fix"))
        )
    }

    func testThrowsWhenRequiredPathIsMissing() {
        XCTAssertThrowsError(try LaunchMode.parse(arguments: ["SnapLite", "--self-check"]))
        XCTAssertThrowsError(try LaunchMode.parse(arguments: ["SnapLite", "--self-check", "--demo"]))
        XCTAssertThrowsError(try LaunchMode.parse(arguments: ["SnapLite", "--recording-check"]))
        XCTAssertThrowsError(try LaunchMode.parse(arguments: ["SnapLite", "--recording-fixture"]))
    }
}
