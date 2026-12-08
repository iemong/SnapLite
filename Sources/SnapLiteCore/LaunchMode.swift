import Foundation

public enum LaunchMode: Equatable, Sendable {
    case normal
    case demo
    case selfCheck(directory: URL, touchGeneralPasteboard: Bool)
    case recordingCheck(directory: URL)
    case recordingFixture(directory: URL)

    public static func parse(arguments: [String]) throws -> LaunchMode {
        if let path = try optionValue("--recording-fixture", in: arguments) {
            return .recordingFixture(directory: URL(fileURLWithPath: path))
        }
        if let path = try optionValue("--recording-check", in: arguments) {
            return .recordingCheck(directory: URL(fileURLWithPath: path))
        }
        if let path = try optionValue("--self-check", in: arguments) {
            let touchClipboard = arguments.contains("--touch-clipboard")
            return .selfCheck(
                directory: URL(fileURLWithPath: path),
                touchGeneralPasteboard: touchClipboard
            )
        }
        if arguments.contains("--demo") {
            return .demo
        }
        return .normal
    }

    private static func optionValue(_ flag: String, in arguments: [String]) throws -> String? {
        guard let index = arguments.firstIndex(of: flag) else {
            return nil
        }
        let valueIndex = index + 1
        guard arguments.count > valueIndex else {
            throw SnapLiteError(message: "\(flag) には出力先ディレクトリの指定が必要です。")
        }
        let value = arguments[valueIndex]
        guard !value.isEmpty, !value.hasPrefix("--") else {
            throw SnapLiteError(message: "\(flag) には有効なパスを指定してください。")
        }
        return value
    }
}
