import XCTest
@testable import SnapLiteCore

final class InstructionBriefTests: XCTestCase {
    func testFormatsMarkdownInstructionBriefWithMarksAndOCR() {
        let marks = [
            Mark(tool: .counter, start: CGPoint(x: 100, y: 200), end: CGPoint(x: 100, y: 200), number: 1),
            Mark(tool: .text, start: CGPoint(x: 120, y: 240), end: CGPoint(x: 120, y: 240), text: "ボタン色を濃く"),
        ]
        let markdown = InstructionBriefFormatter.format(
            imageFilename: "login.png",
            imageSize: CGSize(width: 1200, height: 740),
            note: "ログインボタンの視認性を上げたいです",
            marks: marks,
            ocrText: "Sign In"
        )

        XCTAssertTrue(markdown.contains("# スクリーンショット指示書"))
        XCTAssertTrue(markdown.contains("`login.png` (1200 × 740 px)"))
        XCTAssertTrue(markdown.contains("ログインボタンの視認性を上げたいです"))
        XCTAssertTrue(markdown.contains("番号 1"))
        XCTAssertTrue(markdown.contains("ボタン色を濃く"))
        XCTAssertTrue(markdown.contains("Sign In"))
    }
}
