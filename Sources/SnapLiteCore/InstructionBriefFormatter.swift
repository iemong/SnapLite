import Foundation

public enum InstructionBriefFormatter {
    public static func format(
        imageFilename: String?,
        imageSize: CGSize,
        note: String,
        marks: [Mark],
        ocrText: String? = nil
    ) -> String {
        var sections: [String] = []
        sections.append("# スクリーンショット指示書")

        let targetName = (imageFilename?.isEmpty == false) ? imageFilename! : "capture.png"
        let width = Int(round(imageSize.width))
        let height = Int(round(imageSize.height))
        sections.append("- 対象画像: `\(targetName)` (\(width) × \(height) px)")

        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        sections.append("""
        ## 指示内容
        \(trimmedNote.isEmpty ? "（未入力）" : trimmedNote)
        """)

        sections.append("""
        ## 注釈一覧
        \(summarizeMarks(marks))
        """)

        if let ocrText {
            let trimmedOCR = ocrText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedOCR.isEmpty {
                sections.append("""
                ## 画像内テキスト (OCR)
                ```
                \(trimmedOCR)
                ```
                """)
            }
        }

        return sections.joined(separator: "\n\n") + "\n"
    }

    public static func summarizeMarks(_ marks: [Mark]) -> String {
        guard !marks.isEmpty else {
            return "- なし"
        }

        var lines: [String] = []
        for mark in marks {
            switch mark.tool {
            case .counter:
                let num = mark.number ?? 1
                lines.append("- 番号 \(num): 座標 (\(Int(round(mark.start.x))), \(Int(round(mark.start.y))))")
            case .text:
                lines.append("- テキスト注釈: 「\(mark.text)」")
            case .rectangle:
                let r = mark.rect
                lines.append("- 枠: \(Int(round(r.width))) × \(Int(round(r.height))) px")
            case .arrow:
                lines.append("- 矢印: (\(Int(round(mark.start.x))), \(Int(round(mark.start.y)))) → (\(Int(round(mark.end.x))), \(Int(round(mark.end.y))))")
            case .highlight:
                let r = mark.rect
                lines.append("- ハイライト: \(Int(round(r.width))) × \(Int(round(r.height))) px")
            case .pixelate:
                let r = mark.rect
                lines.append("- モザイク: \(Int(round(r.width))) × \(Int(round(r.height))) px")
            case .select, .crop:
                break
            }
        }
        return lines.isEmpty ? "- なし" : lines.joined(separator: "\n")
    }
}
