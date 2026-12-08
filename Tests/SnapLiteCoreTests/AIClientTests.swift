import XCTest
@testable import SnapLiteCore

final class AIClientTests: XCTestCase {
    func testBuildsRequestsForOllamaOpenAIAnthropicAndGemini() throws {
        let png = Data([1, 2, 3, 4])

        let ollama = try AIClient.makeOCRRequest(
            png: png,
            config: AIConfiguration(provider: .ollama),
            apiKey: ""
        )
        XCTAssertEqual(ollama.url?.absoluteString, "http://localhost:11434/v1/chat/completions")
        XCTAssertNil(ollama.value(forHTTPHeaderField: "Authorization"))

        let openai = try AIClient.makeOCRRequest(
            png: png,
            config: AIConfiguration(provider: .openaiCompatible),
            apiKey: "sk-test"
        )
        XCTAssertEqual(openai.url?.absoluteString, "https://api.openai.com/v1/chat/completions")
        XCTAssertEqual(openai.value(forHTTPHeaderField: "Authorization"), "Bearer sk-test")

        let claude = try AIClient.makeOCRRequest(
            png: png,
            config: AIConfiguration(provider: .anthropic),
            apiKey: "ant-test"
        )
        XCTAssertEqual(claude.url?.absoluteString, "https://api.anthropic.com/v1/messages")
        XCTAssertEqual(claude.value(forHTTPHeaderField: "x-api-key"), "ant-test")
        XCTAssertEqual(claude.value(forHTTPHeaderField: "anthropic-version"), "2023-06-01")

        let gemini = try AIClient.makeOCRRequest(
            png: png,
            config: AIConfiguration(provider: .gemini),
            apiKey: "gem-test"
        )
        XCTAssertEqual(
            gemini.url?.absoluteString,
            "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent"
        )
        XCTAssertEqual(gemini.value(forHTTPHeaderField: "x-goog-api-key"), "gem-test")

        // Reject insecure remote HTTP
        XCTAssertThrowsError(try AIClient.makeOCRRequest(
            png: png,
            config: AIConfiguration(provider: .openaiCompatible, endpointURL: "http://example.com/v1", model: "gpt-4o"),
            apiKey: "k"
        ))
    }

    func testParsesProviderResponsesAndSuggestAnnotationsJSON() async throws {
        let png = Data([1, 2, 3])

        let claudePayload = Data("""
        {"content":[{"type":"text","text":"```json\\n{\\"origin\\":\\"top-left\\",\\"annotations\\":[{\\"kind\\":\\"rect\\",\\"x\\":10,\\"y\\":20,\\"width\\":100,\\"height\\":40,\\"color\\":\\"red\\"}]}\\n```"}]}
        """.utf8)
        let spec = try await AIClient.suggestAnnotations(
            png: png,
            instruction: "ボタンを赤枠で囲んで",
            imageSize: CGSize(width: 800, height: 600),
            ocrBlocks: [],
            config: AIConfiguration(provider: .anthropic),
            apiKey: "ant-key"
        ) { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (claudePayload, response)
        }
        XCTAssertEqual(spec.annotations.count, 1)
        XCTAssertEqual(spec.annotations.first?.kind, "rect")

        let ollamaPayload = Data("""
        {"choices":[{"message":{"content":"# スクリーンショット指示書\\n\\n- 余白を調整"}}]}
        """.utf8)
        let brief = try await AIClient.generateInstructionBrief(
            png: png,
            note: "余白を調整して",
            marks: [],
            ocrText: nil,
            config: AIConfiguration(provider: .ollama),
            apiKey: ""
        ) { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (ollamaPayload, response)
        }
        XCTAssertTrue(brief.contains("スクリーンショット指示書"))
    }

    func testAISettingsMigratesLegacyGeminiPreferences() throws {
        let suiteName = "local.SnapLite.aisettings.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        defaults.set(true, forKey: "geminiOCR")
        defaults.set("gemini-2.5-pro", forKey: "ocrModel")

        let migrated = AISettings(defaults: defaults)
        XCTAssertEqual(migrated.provider, .gemini)
        XCTAssertEqual(migrated.model, "gemini-2.5-pro")

        migrated.update(provider: .ollama, endpointURL: "http://localhost:11434/v1", model: "qwen2.5vl:7b")
        let reloaded = AISettings(defaults: defaults)
        XCTAssertEqual(reloaded.provider, .ollama)
        XCTAssertEqual(reloaded.endpointURL, "http://localhost:11434/v1")
        XCTAssertEqual(reloaded.model, "qwen2.5vl:7b")
    }
}
