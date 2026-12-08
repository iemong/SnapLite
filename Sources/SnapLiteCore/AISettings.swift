import Foundation

public enum AIProviderKind: String, CaseIterable, Codable, Sendable {
    case localOnly
    case ollama
    case openaiCompatible
    case anthropic
    case gemini

    public var displayName: String {
        switch self {
        case .localOnly:
            return "ローカルのみ（Apple Vision / 外部送信なし）"
        case .ollama:
            return "Ollama / Local LLM（OpenAI互換）"
        case .openaiCompatible:
            return "OpenAI / LM Studio（OpenAI互換）"
        case .anthropic:
            return "Anthropic Claude API"
        case .gemini:
            return "Google Gemini API"
        }
    }

    public var defaultEndpointURL: String {
        switch self {
        case .localOnly:
            return ""
        case .ollama:
            return "http://localhost:11434/v1"
        case .openaiCompatible:
            return "https://api.openai.com/v1"
        case .anthropic:
            return "https://api.anthropic.com/v1"
        case .gemini:
            return "https://generativelanguage.googleapis.com/v1beta"
        }
    }

    public var defaultModel: String {
        switch self {
        case .localOnly:
            return ""
        case .ollama:
            return "gemma3:4b"
        case .openaiCompatible:
            return "gpt-4o-mini"
        case .anthropic:
            return "claude-sonnet-4-20250514"
        case .gemini:
            return "gemini-2.5-flash"
        }
    }

    public var requiresAPIKey: Bool {
        switch self {
        case .localOnly, .ollama, .openaiCompatible:
            return false
        case .anthropic, .gemini:
            return true
        }
    }
}

public struct AIConfiguration: Equatable, Sendable {
    public var provider: AIProviderKind
    public var endpointURL: String
    public var model: String

    public init(
        provider: AIProviderKind,
        endpointURL: String? = nil,
        model: String? = nil
    ) {
        self.provider = provider
        self.endpointURL = endpointURL ?? provider.defaultEndpointURL
        self.model = model ?? provider.defaultModel
    }

    public var isRemoteCloudAPI: Bool {
        switch provider {
        case .localOnly:
            return false
        case .anthropic, .gemini:
            return true
        case .ollama, .openaiCompatible:
            guard let host = URL(string: endpointURL)?.host?.lowercased() else {
                return true
            }
            return host != "localhost" && host != "127.0.0.1" && host != "::1"
        }
    }
}

public final class AISettings {
    private enum Key {
        static let provider = "aiProvider"
        static let endpointURL = "aiEndpointURL"
        static let model = "aiModel"
        static let legacyGeminiEnabled = "geminiOCR"
        static let legacyGeminiModel = "ocrModel"
    }

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public static func isValidModelID(_ id: String) -> Bool {
        id.range(of: "^[a-zA-Z0-9._:/-]+$", options: .regularExpression) != nil
    }

    public var provider: AIProviderKind {
        get {
            if let raw = defaults.string(forKey: Key.provider),
               let parsed = AIProviderKind(rawValue: raw)
            {
                return parsed
            }
            if defaults.bool(forKey: Key.legacyGeminiEnabled) {
                return .gemini
            }
            return .localOnly
        }
        set {
            defaults.set(newValue.rawValue, forKey: Key.provider)
            defaults.set(newValue == .gemini, forKey: Key.legacyGeminiEnabled)
        }
    }

    public var endpointURL: String {
        get {
            let stored = defaults.string(forKey: Key.endpointURL)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let stored, !stored.isEmpty {
                return stored
            }
            return provider.defaultEndpointURL
        }
        set {
            defaults.set(newValue, forKey: Key.endpointURL)
        }
    }

    public var model: String {
        get {
            let stored = defaults.string(forKey: Key.model)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let stored, !stored.isEmpty {
                return stored
            }
            if provider == .gemini,
               let legacy = defaults.string(forKey: Key.legacyGeminiModel),
               !legacy.isEmpty
            {
                return legacy
            }
            return provider.defaultModel
        }
        set {
            defaults.set(newValue, forKey: Key.model)
            if provider == .gemini {
                defaults.set(newValue, forKey: Key.legacyGeminiModel)
            }
        }
    }

    public var configuration: AIConfiguration {
        AIConfiguration(provider: provider, endpointURL: endpointURL, model: model)
    }

    public func update(provider: AIProviderKind, endpointURL: String, model: String) {
        self.provider = provider
        self.endpointURL = endpointURL
        self.model = model
    }
}

extension KeychainSecretStore {
    public static func forProvider(_ provider: AIProviderKind) -> KeychainSecretStore {
        switch provider {
        case .gemini:
            return KeychainSecretStore(service: "local.SnapLite.gemini", account: "api-key")
        case .anthropic:
            return KeychainSecretStore(service: "local.SnapLite.ai", account: "anthropic-api-key")
        case .openaiCompatible:
            return KeychainSecretStore(service: "local.SnapLite.ai", account: "openai-api-key")
        case .ollama:
            return KeychainSecretStore(service: "local.SnapLite.ai", account: "ollama-api-key")
        case .localOnly:
            return KeychainSecretStore(service: "local.SnapLite.ai", account: "local-unused")
        }
    }
}
