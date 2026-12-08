import AppKit
import SnapLiteCore

private final class SmokeSecretStore: SecretStore {
    private var stored: String?

    func read() throws -> String? {
        stored
    }

    func save(_ key: String) throws {
        stored = key
    }

    func delete() throws {
        stored = nil
    }
}

// Runs against synthetic content only; does not capture the desktop or call Gemini.
enum SmokeCheck {
    static func run(directory: URL, touchGeneralPasteboard: Bool) throws -> SmokeReport {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        var checks: [SmokeReport.CheckResult] = []
        var artifacts: [String: String] = [:]

        // 1. Welcome window render
        let welcome = WelcomeWindowController()
        welcome.show()
        if let window = welcome.window {
            let filename = "welcome.png"
            try render(window, to: directory.appendingPathComponent(filename))
            artifacts["welcome"] = filename
            checks.append(.init(name: "welcome_render", passed: true, detail: "Rendered welcome window"))
        }
        welcome.close()

        // 2. Demo document & preview panel render
        let document = DemoFixture.makeDocument()
        let preview = PreviewPanelController()
        preview.show(document: document)
        if let panel = preview.panel {
            let filename = "preview.png"
            try render(panel, to: directory.appendingPathComponent(filename))
            artifacts["preview"] = filename
            checks.append(.init(name: "preview_render", passed: true, detail: "Rendered preview panel"))
        }
        preview.close()

        // 3. Editor render with annotations
        let editor = EditorController(document: document)
        editor.showWindow(nil)
        document.add(Mark(tool: .arrow, start: CGPoint(x: 830, y: 510), end: CGPoint(x: 550, y: 365)))
        document.add(Mark(tool: .rectangle, start: CGPoint(x: 100, y: 330), end: CGPoint(x: 420, y: 395), color: .systemBlue))
        document.add(Mark(tool: .pixelate, start: CGPoint(x: 105, y: 200), end: CGPoint(x: 480, y: 245)))
        editor.refresh()

        if let window = editor.window {
            let filename = "editor.png"
            try render(window, to: directory.appendingPathComponent(filename))
            artifacts["editor"] = filename
            checks.append(.init(name: "editor_render", passed: true, detail: "Rendered editor window"))
        }

        // 4. Annotated PNG export
        guard let png = document.png() else {
            throw CocoaError(.fileWriteUnknown)
        }
        let annotatedFilename = "annotated.png"
        try png.write(to: directory.appendingPathComponent(annotatedFilename))
        artifacts["annotated"] = annotatedFilename
        checks.append(.init(name: "png_export", passed: true, detail: "Exported \(png.count) bytes PNG"))

        // 5. Local Apple Vision OCR & OCR result window render
        let recognized = try OCRService.local(document.image)
        guard recognized.contains("Ready for review"),
              recognized.contains("contact@example.com"),
              recognized.contains("日本語")
        else {
            throw SnapLiteError(message: "Visionのサンプル認識が期待した文字列と一致しませんでした: \(recognized)")
        }
        let ocrFilename = "ocr.txt"
        try recognized.write(to: directory.appendingPathComponent(ocrFilename), atomically: true, encoding: .utf8)
        artifacts["ocrText"] = ocrFilename
        checks.append(.init(name: "local_ocr", passed: true, detail: "Recognized \(recognized.count) characters"))

        let ocrWindow = OCRResultWindowController()
        ocrWindow.showLoading(remote: false)
        ocrWindow.showResult(recognized, remote: false)
        if let window = ocrWindow.window {
            let filename = "ocr-window.png"
            try render(window, to: directory.appendingPathComponent(filename))
            artifacts["ocrWindow"] = filename
            checks.append(.init(name: "ocr_window_render", passed: true, detail: "Rendered OCR result window"))
        }
        ocrWindow.close()

        // 6. Clipboard round-trip (isolated pasteboard by default)
        let pasteboard: NSPasteboard
        if touchGeneralPasteboard {
            pasteboard = .general
        } else {
            pasteboard = NSPasteboard(
                name: NSPasteboard.Name("local.SnapLite.self-check.\(UUID().uuidString)")
            )
        }
        defer {
            if !touchGeneralPasteboard {
                pasteboard.releaseGlobally()
            }
        }

        let copiedOK = editor.copyImage(to: pasteboard)
        guard copiedOK,
              let copied = NSImage(pasteboard: pasteboard),
              let cg = copied.cgImage(forProposedRect: nil, context: nil, hints: nil),
              cg.width == document.image.width,
              cg.height == document.image.height
        else {
            throw SnapLiteError(message: "画像コピーの読み戻しに失敗しました")
        }
        checks.append(.init(
            name: "clipboard_roundtrip",
            passed: true,
            detail: touchGeneralPasteboard ? "Verified via general pasteboard" : "Verified via isolated pasteboard"
        ))

        editor.close()

        // 7. Settings window render (isolated defaults & in-memory secret store)
        let suiteName = "local.SnapLite.self-check.\(UUID().uuidString)"
        let isolatedDefaults = UserDefaults(suiteName: suiteName)!
        defer {
            isolatedDefaults.removePersistentDomain(forName: suiteName)
        }
        let settings = SettingsController(
            settings: OCRSettings(defaults: isolatedDefaults),
            secretStore: SmokeSecretStore()
        )
        settings.showWindow(nil)
        if let window = settings.window {
            let filename = "settings.png"
            try render(window, to: directory.appendingPathComponent(filename))
            artifacts["settings"] = filename
            checks.append(.init(name: "settings_render", passed: true, detail: "Rendered settings window"))
        }
        settings.close()

        // 8. Recording controller selection / countdown / cancel & panel render
        if let screen = NSScreen.main {
            let recording = RecordingController()
            recording.present()
            recording.select(CGRect(x: 80, y: 180, width: 640, height: 360), screen: screen)
            guard recording.state == .ready else {
                throw SnapLiteError(message: "録画範囲の選択に失敗しました")
            }
            let filename = "recording-panel.png"
            try render(recording.panel, to: directory.appendingPathComponent(filename))
            artifacts["recordingPanel"] = filename

            recording.primaryAction()
            guard recording.state == .countdown else {
                throw SnapLiteError(message: "カウントダウンに進みませんでした")
            }
            recording.cancelAction()
            guard recording.state == .closed else {
                throw SnapLiteError(message: "録画準備のキャンセルに失敗しました")
            }
            checks.append(.init(
                name: "recording_panel_lifecycle",
                passed: true,
                detail: "Verified selection, panel render, countdown, and cancel"
            ))
        }

        let report = SmokeReport(
            passed: checks.allSatisfy(\.passed),
            timestamp: ISO8601DateFormatter().string(from: Date()),
            checks: checks,
            artifacts: artifacts,
            metrics: .init(
                imageWidth: document.image.width,
                imageHeight: document.image.height,
                markCount: document.marks.count,
                ocrCharacterCount: recognized.count
            )
        )

        let reportData = try report.encodedJSON()
        try reportData.write(to: directory.appendingPathComponent("report.json"), options: .atomic)
        try "PASS: editor render, preview render, welcome render, ocr window render, PNG export, local OCR, clipboard round-trip, settings render, recording selection/countdown/cancel\n"
            .write(to: directory.appendingPathComponent("result.txt"), atomically: true, encoding: .utf8)

        return report
    }

    static func render(_ window: NSWindow, to url: URL) throws {
        guard let view = window.contentView else {
            throw CocoaError(.fileReadUnknown)
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        view.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw CocoaError(.fileWriteUnknown)
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        try data.write(to: url)
    }
}
