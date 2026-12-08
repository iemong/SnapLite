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

        // 2. Quick Access Overlay render
        let document = DemoFixture.makeDocument()
        let quickAccess = QuickAccessOverlayController()
        let quickPanel = quickAccess.show(document: document)
        let quickFilename = "quick-access.png"
        try render(quickPanel, to: directory.appendingPathComponent(quickFilename))
        artifacts["quickAccess"] = quickFilename
        checks.append(.init(name: "quick_access_render", passed: true, detail: "Rendered quick access overlay card"))
        quickAccess.dismissAll()

        // 3. Pin Screenshot window render
        let pinnedManager = PinnedWindowManager()
        let pinnedController = pinnedManager.pin(document: document)
        if let pinnedWindow = pinnedController.window {
            let filename = "pinned.png"
            try render(pinnedWindow, to: directory.appendingPathComponent(filename))
            artifacts["pinned"] = filename
            checks.append(.init(name: "pinned_render", passed: true, detail: "Rendered pinned screenshot window"))
        }
        pinnedManager.closeAll()

        // 4. Annotations (arrow, rectangle, highlight, counter 1/2, text, pixelate) & base PNG export
        document.add(Mark(tool: .highlight, start: CGPoint(x: 75, y: 535), end: CGPoint(x: 615, y: 595), color: ColorPalette.swatches[2].color))
        document.add(Mark(tool: .arrow, start: CGPoint(x: 830, y: 510), end: CGPoint(x: 550, y: 365), color: ColorPalette.swatches[0].color))
        document.add(Mark(tool: .rectangle, start: CGPoint(x: 100, y: 330), end: CGPoint(x: 420, y: 395), color: ColorPalette.swatches[4].color))
        document.add(Mark(tool: .counter, start: CGPoint(x: 92, y: 398), end: CGPoint(x: 92, y: 398), color: ColorPalette.swatches[0].color))
        document.add(Mark(tool: .counter, start: CGPoint(x: 845, y: 515), end: CGPoint(x: 845, y: 515), color: ColorPalette.swatches[4].color))
        document.add(Mark(tool: .text, start: CGPoint(x: 670, y: 340), end: CGPoint(x: 670, y: 340), text: "CleanShot 風に注釈", color: ColorPalette.swatches[3].color))
        document.add(Mark(tool: .pixelate, start: CGPoint(x: 105, y: 200), end: CGPoint(x: 480, y: 245)))

        guard let basePNG = document.png() else {
            throw CocoaError(.fileWriteUnknown)
        }
        let annotatedFilename = "annotated.png"
        try basePNG.write(to: directory.appendingPathComponent(annotatedFilename))
        artifacts["annotated"] = annotatedFilename
        checks.append(.init(name: "png_export", passed: true, detail: "Exported \(basePNG.count) bytes PNG (1200x740)"))

        // 5. Background style export & editor render
        document.setBackground(BackgroundStyle(preset: .sunset, padding: 64, cornerRadius: 16, shadowEnabled: true))
        guard let bgPNG = document.png(),
              let bgRep = NSBitmapImageRep(data: bgPNG),
              bgRep.pixelsWide == 1328,
              bgRep.pixelsHigh == 868
        else {
            throw SnapLiteError(message: "背景付きPNGの書き出しサイズが一致しません")
        }
        let bgFilename = "annotated-background.png"
        try bgPNG.write(to: directory.appendingPathComponent(bgFilename))
        artifacts["annotatedBackground"] = bgFilename
        checks.append(.init(name: "background_export", passed: true, detail: "Exported \(bgRep.pixelsWide)x\(bgRep.pixelsHigh) sunset background PNG"))

        let suiteName = "local.SnapLite.self-check.\(UUID().uuidString)"
        let isolatedDefaults = UserDefaults(suiteName: suiteName)!
        defer {
            isolatedDefaults.removePersistentDomain(forName: suiteName)
        }
        let isolatedAISettings = AISettings(defaults: isolatedDefaults)

        let editor = EditorController(document: document, aiSettings: isolatedAISettings)
        editor.showWindow(nil)
        editor.refresh()
        if let window = editor.window {
            let filename = "editor.png"
            try render(window, to: directory.appendingPathComponent(filename))
            artifacts["editor"] = filename
            checks.append(.init(name: "editor_render", passed: true, detail: "Rendered editor window with background style"))

            editor.setInstructionPanelVisible(true)
            editor.formatInstructionBrief("右のカードのボタン余白をもう少し広くして、視認性を上げたいです。")
            let instructionFilename = "editor-instruction.png"
            try render(window, to: directory.appendingPathComponent(instructionFilename))
            artifacts["editorInstruction"] = instructionFilename
            checks.append(.init(name: "instruction_panel_render", passed: true, detail: "Rendered editor with instruction brief panel"))
            editor.setInstructionPanelVisible(false)
        }

        // 6. Crop & undo round-trip
        let beforeCropSize = document.outputSize
        document.setCrop(CGRect(x: 80, y: 160, width: 640, height: 320))
        guard Int(round(document.outputSize.width)) == 640 + 128 else {
            throw SnapLiteError(message: "切り抜き後の出力幅が期待値と一致しません")
        }
        document.undo()
        guard document.outputSize == beforeCropSize else {
            throw SnapLiteError(message: "切り抜きUndoで元のサイズに戻りませんでした")
        }
        checks.append(.init(name: "crop_and_undo", passed: true, detail: "Verified crop and undo restoration"))

        // 7. Local Apple Vision OCR & OCR result window render (using clean image)
        let cleanDocument = DemoFixture.makeDocument()
        let recognized = try OCRService.local(cleanDocument.image)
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

        // 8. Clipboard round-trip (isolated pasteboard by default)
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
              cg.width == Int(round(document.outputSize.width)),
              cg.height == Int(round(document.outputSize.height))
        else {
            throw SnapLiteError(message: "画像コピーの読み戻しに失敗しました")
        }
        checks.append(.init(
            name: "clipboard_roundtrip",
            passed: true,
            detail: touchGeneralPasteboard ? "Verified via general pasteboard" : "Verified via isolated pasteboard"
        ))

        editor.close()

        // 9. History store round-trip (isolated temporary directory)
        let historyDir = directory.appendingPathComponent("history-smoke", isDirectory: true)
        let historyStore = CaptureHistoryStore(directory: historyDir, maxEntries: 5)
        let entry = try historyStore.record(document: cleanDocument)
        guard historyStore.entries().count == 1,
              let reloaded = historyStore.loadDocument(for: entry),
              reloaded.image.width == cleanDocument.image.width
        else {
            throw SnapLiteError(message: "撮影履歴の保存・読込に失敗しました")
        }
        try historyStore.clear()
        try? FileManager.default.removeItem(at: historyDir)
        checks.append(.init(name: "history_roundtrip", passed: true, detail: "Verified isolated capture history record/load/clear"))

        // 10. Settings window render (isolated defaults & in-memory secret store)
        let settings = SettingsController(
            aiSettings: isolatedAISettings,
            secretStoreProvider: { _ in SmokeSecretStore() }
        )
        settings.showWindow(nil)
        if let window = settings.window {
            let filename = "settings.png"
            try render(window, to: directory.appendingPathComponent(filename))
            artifacts["settings"] = filename
            checks.append(.init(name: "settings_render", passed: true, detail: "Rendered settings window"))
        }
        settings.close()

        // 11. Recording controller selection / countdown / cancel & panel render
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
                imageWidth: Int(round(document.outputSize.width)),
                imageHeight: Int(round(document.outputSize.height)),
                markCount: document.marks.count,
                ocrCharacterCount: recognized.count
            )
        )

        let reportData = try report.encodedJSON()
        try reportData.write(to: directory.appendingPathComponent("report.json"), options: .atomic)
        try "PASS: welcome, quick-access, pinned, editor, background, crop, local OCR, clipboard, history, settings, recording\n"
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
