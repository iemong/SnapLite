import Foundation

public struct SmokeReport: Codable, Equatable, Sendable {
    public struct CheckResult: Codable, Equatable, Sendable {
        public let name: String
        public let passed: Bool
        public let detail: String

        public init(name: String, passed: Bool, detail: String) {
            self.name = name
            self.passed = passed
            self.detail = detail
        }
    }

    public struct Metrics: Codable, Equatable, Sendable {
        public let imageWidth: Int
        public let imageHeight: Int
        public let markCount: Int
        public let ocrCharacterCount: Int

        public init(
            imageWidth: Int,
            imageHeight: Int,
            markCount: Int,
            ocrCharacterCount: Int
        ) {
            self.imageWidth = imageWidth
            self.imageHeight = imageHeight
            self.markCount = markCount
            self.ocrCharacterCount = ocrCharacterCount
        }
    }

    public let passed: Bool
    public let timestamp: String
    public let checks: [CheckResult]
    public let artifacts: [String: String]
    public let metrics: Metrics

    public init(
        passed: Bool,
        timestamp: String,
        checks: [CheckResult],
        artifacts: [String: String],
        metrics: Metrics
    ) {
        self.passed = passed
        self.timestamp = timestamp
        self.checks = checks
        self.artifacts = artifacts
        self.metrics = metrics
    }

    public func encodedJSON() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}
