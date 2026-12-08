import AVFoundation
import Foundation

public enum RecordingFile {
    public static func validate(_ url: URL) async throws {
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let duration = try await asset.load(.duration)
        guard !tracks.isEmpty, duration.seconds.isFinite, duration.seconds > 0 else {
            throw SnapLiteError(message: "有効な映像がありません。画面収録の許可と録画開始操作を確認してください。")
        }
    }

    public static func save(_ temporary: URL, to destination: URL) throws {
        let manager = FileManager.default
        let staged = destination
            .deletingLastPathComponent()
            .appendingPathComponent(".SnapLite-\(UUID().uuidString).\(destination.pathExtension)")
        defer { try? manager.removeItem(at: staged) }

        try manager.copyItem(at: temporary, to: staged)
        if manager.fileExists(atPath: destination.path) {
            _ = try manager.replaceItemAt(destination, withItemAt: staged)
        } else {
            try manager.moveItem(at: staged, to: destination)
        }
        try? manager.removeItem(at: temporary)
    }
}
