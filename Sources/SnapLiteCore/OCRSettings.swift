import Foundation

public enum OCRProvider: String, CaseIterable, Sendable {
    case appleVision
    case gemini
}

public final class OCRSettings {
    public static let defaultModel = "gemini-2.5-flash"

    private enum Key {
        static let geminiEnabled = "geminiOCR"
        static let model = "ocrModel"
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public static func isValidModelID(_ id: String) -> Bool {
        id.range(of: "^[a-zA-Z0-9._-]+$", options: .regularExpression) != nil
    }

    public var provider: OCRProvider {
        get {
            defaults.bool(forKey: Key.geminiEnabled) ? .gemini : .appleVision
        }
        set {
            defaults.set(newValue == .gemini, forKey: Key.geminiEnabled)
        }
    }

    public var geminiModel: String {
        get {
            let stored = defaults.string(forKey: Key.model)
            if let stored, !stored.isEmpty {
                return stored
            }
            return Self.defaultModel
        }
        set {
            defaults.set(newValue, forKey: Key.model)
        }
    }
}
