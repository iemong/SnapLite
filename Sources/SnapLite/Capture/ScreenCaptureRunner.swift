import AppKit
import SnapLiteCore

final class ScreenCaptureRunner {
    private var activeProcess: Process?

    var isCapturing: Bool {
        activeProcess != nil
    }

    func ensureAccess() -> Bool {
        if CGPreflightScreenCaptureAccess() {
            return true
        }
        if CGRequestScreenCaptureAccess() {
            return true
        }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "画面収録の許可が必要です"
        alert.informativeText = "システム設定でSnapLiteの画面収録を許可し、必要に応じてアプリを再起動してください。"
        alert.addButton(withTitle: "システム設定を開く")
        alert.addButton(withTitle: "あとで")
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")
        {
            NSWorkspace.shared.open(url)
        }
        return false
    }

    func capture(arguments: [String], completion: @escaping (CGImage?) -> Void) {
        guard activeProcess == nil else {
            NSSound.beep()
            return
        }
        guard ensureAccess() else {
            return
        }

        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnapLite-\(UUID().uuidString)", isDirectory: true)
        do {
            try FileManager.default.createDirectory(
                at: folder,
                withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        } catch {
            showError("撮影の準備ができませんでした", detail: error.localizedDescription)
            return
        }

        let url = folder.appendingPathComponent("capture.png")
        NSApp.hide(nil)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = ["-x", "-t", "png"] + arguments + [url.path]
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async {
                defer { try? FileManager.default.removeItem(at: folder) }
                self?.activeProcess = nil
                let cgImage = NSImage(contentsOf: url)?
                    .cgImage(forProposedRect: nil, context: nil, hints: nil)
                if let cgImage {
                    completion(cgImage)
                } else if arguments.contains("-i") {
                    NSApp.unhide(nil)
                } else {
                    showError(
                        "撮影できませんでした",
                        detail: "システム設定 → プライバシーとセキュリティ → 画面収録でSnapLiteを許可してください。"
                    )
                }
            }
        }

        activeProcess = process
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            do {
                try process.run()
            } catch {
                self?.activeProcess = nil
                try? FileManager.default.removeItem(at: folder)
                showError("撮影を開始できませんでした", detail: error.localizedDescription)
            }
        }
    }
}
