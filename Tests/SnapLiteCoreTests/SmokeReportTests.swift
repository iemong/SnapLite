import XCTest
@testable import SnapLiteCore

final class SmokeReportTests: XCTestCase {
    func testEncodedJSONRoundTrip() throws {
        let report = SmokeReport(
            passed: true,
            timestamp: "2026-12-08T00:00:00Z",
            checks: [
                .init(name: "editor_render", passed: true, detail: "OK"),
            ],
            artifacts: [
                "editor": "editor.png",
            ],
            metrics: .init(
                imageWidth: 1200,
                imageHeight: 740,
                markCount: 3,
                ocrCharacterCount: 42
            )
        )

        let data = try report.encodedJSON()
        let decoded = try JSONDecoder().decode(SmokeReport.self, from: data)
        XCTAssertEqual(decoded, report)
    }
}
