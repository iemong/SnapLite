import AppKit

// Runs against synthetic content only; does not capture the desktop or call Gemini.
enum SmokeCheck {
    static func run(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let document = AppDelegate.demoDocument()
        let editor = EditorController(document: document)
        editor.showWindow(nil)
        document.add(Mark(tool: .arrow, start: CGPoint(x: 830, y: 510), end: CGPoint(x: 550, y: 365)))
        document.add(Mark(tool: .pixelate, start: CGPoint(x: 105, y: 200), end: CGPoint(x: 480, y: 245)))
        editor.refresh()
        try render(editor.window!, to: directory.appendingPathComponent("editor.png"))
        guard let png = document.png() else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: directory.appendingPathComponent("annotated.png"))
        let recognized = try OCRService.local(document.image)
        guard recognized.contains("Ready for review"), recognized.contains("contact@example.com"), recognized.contains("日本語") else {
            throw OCRFailure(message: "Visionのサンプル認識が期待した文字列と一致しませんでした: \(recognized)")
        }
        try recognized.write(to: directory.appendingPathComponent("ocr.txt"), atomically: true, encoding: .utf8)
        editor.copyImage()
        guard let copied = NSImage(pasteboard: .general), let cg = copied.cgImage(forProposedRect: nil, context: nil, hints: nil), cg.width == document.image.width, cg.height == document.image.height else { throw OCRFailure(message: "画像コピーの読み戻しに失敗しました") }
        let settings = SettingsController(); settings.showWindow(nil)
        try render(settings.window!, to: directory.appendingPathComponent("settings.png"))
        settings.close(); editor.close()
        if let screen = NSScreen.main {
            let recording = RecordingController()
            recording.present()
            recording.select(CGRect(x: 80, y: 180, width: 640, height: 360), screen: screen)
            guard recording.state == .ready else { throw OCRFailure(message: "録画範囲の選択に失敗しました") }
            try render(recording.panel, to: directory.appendingPathComponent("recording-panel.png"))
            recording.primaryAction()
            guard recording.state == .countdown else { throw OCRFailure(message: "カウントダウンに進みませんでした") }
            recording.cancelAction()
            guard recording.state == .closed else { throw OCRFailure(message: "録画準備のキャンセルに失敗しました") }
        }
        try "PASS: editor render, PNG export, local OCR, clipboard round-trip, settings render, recording selection/countdown/cancel\n".write(to: directory.appendingPathComponent("result.txt"), atomically: true, encoding: .utf8)
    }
    static func render(_ window: NSWindow, to url: URL) throws {
        guard let view = window.contentView else { throw CocoaError(.fileReadUnknown) }
        view.layoutSubtreeIfNeeded(); view.display()
        RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.25))
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw CocoaError(.fileWriteUnknown) }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let data = rep.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: url)
    }
}
