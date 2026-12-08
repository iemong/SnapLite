import XCTest
@testable import SnapLiteCore

final class OCRTests: XCTestCase {
    func testGeminiRequestKeepsKeyOutOfURLAndSendsPNG() throws {
        let request = try OCRService.makeRequest(png: Data([1, 2, 3]), key: "test-placeholder", model: "gemini-2.5-flash")
        XCTAssertFalse(request.url!.absoluteString.contains("test-placeholder"))
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-goog-api-key"), "test-placeholder")

        let root = try JSONSerialization.jsonObject(with: XCTUnwrap(request.httpBody)) as! [String: Any]
        XCTAssertNotNil(root["contents"])
        XCTAssertNotNil(root["systemInstruction"])

        XCTAssertThrowsError(try OCRService.makeRequest(png: Data(), key: "", model: "gemini-2.5-flash"))
        XCTAssertThrowsError(try OCRService.makeRequest(png: Data(), key: "x", model: "../bad?key=x"))
        XCTAssertThrowsError(try OCRService.makeRequest(png: Data(repeating: 0, count: 14_000_001), key: "x", model: "gemini-2.5-flash"))
    }

    func testGeminiErrorsAndTruncatedResultsDoNotBecomeOCRText() throws {
        XCTAssertThrowsError(try OCRService.parse(Data(), status: 429))
        XCTAssertThrowsError(try OCRService.parse(Data("{\"candidates\":[]}".utf8), status: 200))

        let truncated = Data("{\"candidates\":[{\"finishReason\":\"MAX_TOKENS\",\"content\":{\"parts\":[{\"text\":\"partial\"}]}}]}".utf8)
        XCTAssertThrowsError(try OCRService.parse(truncated, status: 200))

        let ok = Data("{\"candidates\":[{\"finishReason\":\"STOP\",\"content\":{\"parts\":[{\"thought\":true,\"text\":\"hidden\"},{\"text\":\"日本語\\nHello\"}]}}]}".utf8)
        XCTAssertEqual(try OCRService.parse(ok, status: 200), "日本語\nHello")
    }

    func testGeminiUsesInjectedTransportAndHandlesSuccessAndFailure() async throws {
        let okPayload = Data("{\"candidates\":[{\"finishReason\":\"STOP\",\"content\":{\"parts\":[{\"text\":\"Mocked OCR\"}]}}]}".utf8)
        let okResult = try await OCRService.gemini(png: Data([1, 2, 3]), key: "secret", model: "gemini-2.5-flash") { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "x-goog-api-key"), "secret")
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (okPayload, response)
        }
        XCTAssertEqual(okResult, "Mocked OCR")

        do {
            _ = try await OCRService.gemini(png: Data([1, 2, 3]), key: "secret", model: "gemini-2.5-flash") { request in
                let response = HTTPURLResponse(url: request.url!, statusCode: 403, httpVersion: nil, headerFields: nil)!
                return (Data(), response)
            }
            XCTFail("Expected SnapLiteError for HTTP 403")
        } catch let error as SnapLiteError {
            XCTAssertTrue(error.message.contains("APIキー"))
        }
    }

    func testOCRSettingsPersistsProviderAndModelAndValidatesModelID() throws {
        let suiteName = "local.SnapLite.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let settings = OCRSettings(defaults: defaults)
        XCTAssertEqual(settings.provider, .appleVision)
        XCTAssertEqual(settings.geminiModel, OCRSettings.defaultModel)

        settings.provider = .gemini
        settings.geminiModel = "gemini-2.5-pro"

        let reloaded = OCRSettings(defaults: defaults)
        XCTAssertEqual(reloaded.provider, .gemini)
        XCTAssertEqual(reloaded.geminiModel, "gemini-2.5-pro")

        XCTAssertTrue(OCRSettings.isValidModelID("gemini-2.5-flash"))
        XCTAssertFalse(OCRSettings.isValidModelID("../bad"))
        XCTAssertFalse(OCRSettings.isValidModelID(""))
    }
}
