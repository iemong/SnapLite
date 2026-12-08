import AppKit
import Foundation

public struct CaptureHistoryEntry: Codable, Equatable, Sendable {
    public let id: UUID
    public let createdAt: Date
    public let width: Int
    public let height: Int
    public let filename: String

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        width: Int,
        height: Int,
        filename: String
    ) {
        self.id = id
        self.createdAt = createdAt
        self.width = width
        self.height = height
        self.filename = filename
    }
}

public final class CaptureHistoryStore {
    private let directory: URL
    private let maxEntries: Int
    private let indexURL: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(directory: URL, maxEntries: Int = 20) {
        self.directory = directory
        self.maxEntries = max(1, maxEntries)
        self.indexURL = directory.appendingPathComponent("index.json")

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    public static func defaultDirectory() -> URL {
        let appSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        return appSupport
            .appendingPathComponent("SnapLite", isDirectory: true)
            .appendingPathComponent("History", isDirectory: true)
    }

    @discardableResult
    public func record(document: CaptureDocument) throws -> CaptureHistoryEntry {
        guard let pngData = document.png() else {
            throw SnapLiteError(message: "履歴用の画像を作成できませんでした")
        }

        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)

        let id = UUID()
        let filename = "\(id.uuidString).png"
        let fileURL = directory.appendingPathComponent(filename)
        try pngData.write(to: fileURL, options: .atomic)

        let entry = CaptureHistoryEntry(
            id: id,
            createdAt: Date(),
            width: Int(round(document.outputSize.width)),
            height: Int(round(document.outputSize.height)),
            filename: filename
        )

        var list = entries()
        list.insert(entry, at: 0)
        if list.count > maxEntries {
            let overflow = list[maxEntries...]
            for obsolete in overflow {
                try? manager.removeItem(at: directory.appendingPathComponent(obsolete.filename))
            }
            list = Array(list.prefix(maxEntries))
        }

        let data = try encoder.encode(list)
        try data.write(to: indexURL, options: .atomic)
        return entry
    }

    public func entries() -> [CaptureHistoryEntry] {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? decoder.decode([CaptureHistoryEntry].self, from: data)
        else {
            return []
        }
        return decoded.filter {
            FileManager.default.fileExists(atPath: directory.appendingPathComponent($0.filename).path)
        }
    }

    public func loadDocument(for entry: CaptureHistoryEntry) -> CaptureDocument? {
        let fileURL = directory.appendingPathComponent(entry.filename)
        guard let image = NSImage(contentsOf: fileURL)?
            .cgImage(forProposedRect: nil, context: nil, hints: nil)
        else {
            return nil
        }
        return CaptureDocument(image: image)
    }

    public func clear() throws {
        let manager = FileManager.default
        if manager.fileExists(atPath: directory.path) {
            for entry in entries() {
                try? manager.removeItem(at: directory.appendingPathComponent(entry.filename))
            }
            try? manager.removeItem(at: indexURL)
        }
    }
}
