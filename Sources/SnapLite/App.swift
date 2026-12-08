import AppKit
import Carbon
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem!
    var editors: [EditorController] = []
    var preview: NSPanel?
    var previewDocument: CaptureDocument?
    var settings: SettingsController?
    var welcome: NSWindow?
    var ocrWindow: NSWindow?
    var captureProcess: Process?
    var recording = false
    var recordingController: RecordingController?
    var hotKeys: [EventHotKeyRef] = []
    var eventHandler: EventHandlerRef?
    var keyMonitor: Any?
    var ocrTask: Task<Void, Never>?
    var ocrText: NSTextView?
    var recordItem: NSMenuItem!
    var recordLabel: NSMenuItem!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        if let index = CommandLine.arguments.firstIndex(of: "--recording-fixture"), CommandLine.arguments.count > index + 1 {
            do { try RecordingCheck.fixture(at: URL(fileURLWithPath: CommandLine.arguments[index+1])) } catch { exit(1) }
            return
        }
        buildMenus(); registerShortcuts()
        if let index = CommandLine.arguments.firstIndex(of: "--recording-check"), CommandLine.arguments.count > index + 1 {
            Task { @MainActor in
                do { try await RecordingCheck.run(at: URL(fileURLWithPath: CommandLine.arguments[index+1])); print("Recording integration check passed"); NSApp.terminate(nil) }
                catch { fputs("Recording check: \(error.localizedDescription)\n", stderr); exit(1) }
            }
            return
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let editor = self.editors.first(where: { $0.window == NSApp.keyWindow }), !(NSApp.keyWindow?.firstResponder is NSTextView) else { return event }
            if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "c" { editor.copyImage(); return nil }
            if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "s" { editor.saveImage(); return nil }
            if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "z" {
                if event.modifierFlags.contains(.shift) { editor.redoMark() } else { editor.undoMark() }; return nil
            }
            if event.modifierFlags.intersection([.command, .control, .option]).isEmpty, let chars = event.characters, let n = Int(chars), (1...4).contains(n) {
                editor.tools.selectedSegment = n-1; editor.toolChanged(); return nil
            }
            return event
        }
        if let index = CommandLine.arguments.firstIndex(of: "--self-check"), CommandLine.arguments.count > index + 1 {
            do {
                try SmokeCheck.run(directory: URL(fileURLWithPath: CommandLine.arguments[index + 1]))
                print("SnapLite self-check passed")
                NSApp.terminate(nil)
            } catch {
                fputs("SnapLite self-check failed: \(error.localizedDescription)\n", stderr)
                exit(1)
            }
            return
        }
        if CommandLine.arguments.contains("--demo") { openEditor(Self.demoDocument()) }
        else { showWelcome() }
    }
    func buildMenus() {
        let main = NSMenu(); let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu(); appMenu.addItem(withTitle: "SnapLiteを終了", action: #selector(quit), keyEquivalent: "q").target = self; appItem.submenu = appMenu
        let editItem = NSMenuItem(title: "編集", action: nil, keyEquivalent: ""); main.addItem(editItem)
        let edit = NSMenu(title: "編集"); editItem.submenu = edit
        for (title, action, key) in [("切り取り", "cut:", "x"), ("コピー", "copy:", "c"), ("貼り付け", "paste:", "v"), ("すべて選択", "selectAll:", "a")] { edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key) }
        NSApp.mainMenu = main
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "SnapLite")
        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, _ key: String = "") -> NSMenuItem { let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key); item.target = self; return item }
        _ = add("範囲を撮影    ⌃⇧⌘4", #selector(captureRegion))
        _ = add("ウィンドウを撮影    ⌃⇧⌘5", #selector(captureWindow))
        _ = add("全画面を撮影", #selector(captureScreen))
        menu.addItem(.separator())
        recordItem = add("画面を録画…", #selector(startRecording))
        recordLabel = add("録画を停止して保存", #selector(stopRecording)); recordLabel.isHidden = true
        menu.addItem(.separator())
        _ = add("範囲から文字を認識    ⌃⇧⌘6", #selector(captureOCR))
        _ = add("画像を開く…", #selector(importImage))
        menu.addItem(.separator())
        _ = add("設定…", #selector(showSettings), ",")
        _ = add("使い方", #selector(showWelcome))
        _ = add("終了", #selector(quit), "q")
        statusItem.menu = menu
    }
    func registerShortcuts() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return noErr }
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let app = Unmanaged<AppDelegate>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async { switch id.id { case 1: app.captureRegion(); case 2: app.captureWindow(); default: app.captureOCR() } }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &eventHandler)
        for (index, code) in [kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6].enumerated() {
            var ref: EventHotKeyRef?
            if RegisterEventHotKey(UInt32(code), UInt32(controlKey | shiftKey | cmdKey), EventHotKeyID(signature: 0x534E4150, id: UInt32(index+1)), GetApplicationEventTarget(), 0, &ref) == noErr, let ref { hotKeys.append(ref) }
        }
    }
    func ensureCaptureAccess() -> Bool {
        if CGPreflightScreenCaptureAccess() { return true }
        if CGRequestScreenCaptureAccess() { return true }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "画面収録の許可が必要です"
        alert.informativeText = "システム設定でSnapLiteの画面収録を許可し、必要に応じてアプリを再起動してください。"
        alert.addButton(withTitle: "システム設定を開く"); alert.addButton(withTitle: "あとで")
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
        }
        return false
    }
    @objc func captureRegion() { capture(arguments: ["-i", "-s"]) }
    @objc func captureWindow() { capture(arguments: ["-i", "-w", "-o"]) }
    @objc func captureScreen() { capture(arguments: ["-m"]) }
    @objc func captureOCR() { capture(arguments: ["-i", "-s"], ocr: true) }
    func capture(arguments: [String], ocr: Bool = false) {
        guard captureProcess == nil, recordingController == nil else { NSSound.beep(); return }
        guard ensureCaptureAccess() else { return }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SnapLite-\(UUID().uuidString)", isDirectory: true)
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
        catch { showError("撮影の準備ができませんでした", detail: error.localizedDescription); return }
        let url = folder.appendingPathComponent("capture.png")
        NSApp.hide(nil)
        let process = Process(); process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture"); process.arguments = ["-x", "-t", "png"] + arguments + [url.path]
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] process in
            DispatchQueue.main.async {
                defer { try? FileManager.default.removeItem(at: folder) }
                guard let self else { return }; self.captureProcess = nil
                if let image = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                    let doc = CaptureDocument(image: image)
                    if ocr { self.recognize(doc) } else { self.showPreview(doc) }
                } else if arguments.contains("-i") { NSApp.unhide(nil) } else { showError("撮影できませんでした", detail: "システム設定 → プライバシーとセキュリティ → 画面収録でSnapLiteを許可してください。") }
            }
        }
        captureProcess = process
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            do { try process.run() } catch { self?.captureProcess = nil; try? FileManager.default.removeItem(at: folder); showError("撮影を開始できませんでした", detail: error.localizedDescription) }
        }
    }
    func showPreview(_ document: CaptureDocument) {
        preview?.close(); previewDocument = document
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 350, height: 250), styleMask: [.titled, .closable, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.title = "SnapLite"; panel.level = .floating; panel.isReleasedWhenClosed = false; panel.hidesOnDeactivate = false
        let image = NSImageView(); image.image = NSImage(cgImage: document.image, size: document.size); image.imageScaling = .scaleProportionallyUpOrDown
        let edit = actionButton("編集", "pencil", target: self, action: #selector(editPreview))
        let copy = actionButton("コピー", "doc.on.doc", target: self, action: #selector(copyPreview))
        let ocr = actionButton("OCR", "text.viewfinder", target: self, action: #selector(ocrPreview))
        let buttons = NSStackView(views: [edit, ocr, copy]); buttons.spacing = 8
        let root = panel.contentView!
        for view in [image, buttons] { root.addSubview(view); view.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([image.topAnchor.constraint(equalTo: root.topAnchor, constant: 12), image.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12), image.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12), image.bottomAnchor.constraint(equalTo: buttons.topAnchor, constant: -12), buttons.centerXAnchor.constraint(equalTo: root.centerXAnchor), buttons.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12)])
        let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        if let frame = screen?.visibleFrame { panel.setFrameOrigin(NSPoint(x: frame.maxX-370, y: frame.minY+20)) }
        preview = panel; NSApp.unhide(nil); panel.orderFrontRegardless()
    }
    @objc func editPreview() { if let doc = previewDocument { preview?.close(); openEditor(doc) } }
    @objc func copyPreview() { guard let doc = previewDocument, let image = doc.rendered() else { return }; NSPasteboard.general.clearContents(); if NSPasteboard.general.writeObjects([NSImage(cgImage: image, size: doc.size)]) { preview?.close() } }
    @objc func ocrPreview() { if let doc = previewDocument { recognize(doc) } }
    func openEditor(_ document: CaptureDocument) {
        let editor = EditorController(document: document)
        editor.onOCR = { [weak self, weak editor] in if let doc = editor?.captureDocument { self?.recognize(doc) } }
        editor.onClose = { [weak self, weak editor] in self?.editors.removeAll { $0 === editor } }
        editors.append(editor); NSApp.activate(ignoringOtherApps: true); editor.showWindow(nil)
    }
    @objc func importImage() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.png, .jpeg, .tiff, .heic]; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url, let image = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
        openEditor(CaptureDocument(image: image))
    }
    @objc func showSettings() { if settings == nil { settings = SettingsController() }; NSApp.activate(ignoringOtherApps: true); settings?.showWindow(nil) }
    @objc func startRecording() {
        guard captureProcess == nil, recordingController == nil else { NSSound.beep(); return }
        guard ensureCaptureAccess() else { return }
        let controller = RecordingController(); recordingController = controller
        controller.onState = { [weak self] title, active in
            self?.recording = active; self?.statusItem.button?.title = " " + title
            self?.recordLabel.isHidden = !active; self?.recordItem.isHidden = true
        }
        controller.onClose = { [weak self] in
            self?.recordingController = nil; self?.recording = false
            self?.recordItem.isHidden = false; self?.recordLabel.isHidden = true; self?.statusItem.button?.title = ""
        }
        controller.present()
    }
    @objc func stopRecording() { recordingController?.stop() }
    func recognize(_ document: CaptureDocument) {
        guard ocrTask == nil else { ocrWindow?.makeKeyAndOrderFront(nil); return }
        let remote = UserDefaults.standard.bool(forKey: "geminiOCR")
        let key: String
        do { key = remote ? (try KeyStore.read() ?? "") : ""; if remote && key.isEmpty { showSettings(); return } }
        catch { showError("APIキーを読み取れませんでした", detail: error.localizedDescription); return }
        guard let image = document.rendered(), let png = document.png() else { return }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 430), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = remote ? "OCR — Geminiに送信して認識中…" : "OCR — Mac内で認識中…"; window.isReleasedWhenClosed = false
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true
        let copy = actionButton("テキストをコピー", "doc.on.doc", target: self, action: #selector(copyOCR))
        copy.isEnabled = false
        let root = window.contentView!
        for view in [scroll, copy] { view.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(view) }
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: root.topAnchor), scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: copy.topAnchor, constant: -12), copy.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16), copy.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12)
        ])
        root.layoutSubtreeIfNeeded()
        let text = NSTextView(frame: scroll.bounds); text.isEditable = true; text.isRichText = false; text.font = .systemFont(ofSize: 15); text.textContainerInset = NSSize(width: 20, height: 20); text.autoresizingMask = [.width]; text.isVerticallyResizable = true; text.textContainer?.widthTracksTextView = true
        scroll.documentView = text; text.string = "文字を認識しています…\n結果はここで編集し、⌘A → ⌘C でコピーできます。"
        ocrWindow?.close(); ocrWindow = window; ocrText = text; window.center(); NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil)
        let model = UserDefaults.standard.string(forKey: "ocrModel") ?? "gemini-2.5-flash"
        ocrTask = Task { @MainActor [weak self] in
            do {
                let result: String
                if remote { result = try await OCRService.gemini(png: png, key: key, model: model) }
                else { result = try await Task.detached { try OCRService.local(image) }.value }
                copy.isEnabled = !result.isEmpty
                text.string = result.isEmpty ? "文字が見つかりませんでした。" : result; window.title = remote ? "OCR — Gemini · 結果を確認してコピー" : "OCR — Apple Vision · 結果を確認してコピー"; self?.ocrTask = nil
            } catch { text.string = error.localizedDescription; window.title = "OCR — 認識できませんでした"; self?.ocrTask = nil }
        }
    }
    @objc func copyOCR(_ sender: NSButton) {
        guard let text = ocrText, !text.string.isEmpty else { return }
        NSPasteboard.general.clearContents()
        if NSPasteboard.general.setString(text.string, forType: .string) { sender.title = "コピーしました" }
    }
    @objc func showWelcome() {
        if let welcome { NSApp.activate(ignoringOtherApps: true); welcome.makeKeyAndOrderFront(nil); return }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 410), styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "SnapLite"; window.isReleasedWhenClosed = false
        let title = NSTextField(labelWithString: "撮る。伝える。読み取る。"); title.font = .systemFont(ofSize: 25, weight: .bold)
        let subtitle = NSTextField(wrappingLabelWithString: "スクリーンショット、録画、OCR。\n必要な操作を、メニューバーからすぐに。"); subtitle.textColor = .secondaryLabelColor
        let capture = actionButton("範囲を撮影    ⌃⇧⌘4", "viewfinder", target: self, action: #selector(captureRegion))
        let record = actionButton("画面を録画", "record.circle", target: self, action: #selector(startRecording))
        let ocr = actionButton("範囲から文字を認識    ⌃⇧⌘6", "text.viewfinder", target: self, action: #selector(captureOCR))
        let open = actionButton("画像を開いて試す", "photo", target: self, action: #selector(importImage))
        let preferences = actionButton("OCRの設定", "gearshape", target: self, action: #selector(showSettings))
        let note = NSTextField(wrappingLabelWithString: "撮影時に必要な画面収録の許可は、macOSの案内に従って設定してください。"); note.font = .systemFont(ofSize: 11); note.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [title, subtitle, capture, record, ocr, open, preferences, note]); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 14; stack.translatesAutoresizingMaskIntoConstraints = false
        window.contentView!.addSubview(stack); NSLayoutConstraint.activate([stack.topAnchor.constraint(equalTo: window.contentView!.topAnchor, constant: 24), stack.leadingAnchor.constraint(equalTo: window.contentView!.leadingAnchor, constant: 28), stack.trailingAnchor.constraint(equalTo: window.contentView!.trailingAnchor, constant: -28)])
        welcome = window; window.center(); NSApp.activate(ignoringOtherApps: true); window.makeKeyAndOrderFront(nil)
    }
    @objc func quit() {
        if recordingController != nil { showError("録画パネルで停止・保存、またはキャンセルしてから終了してください"); return }
        NSApp.terminate(nil)
    }
    static func demoDocument() -> CaptureDocument {
        let context = CGContext(data: nil, width: 1200, height: 740, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSColor(calibratedRed: 0.96, green: 0.97, blue: 0.99, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: 1200, height: 740).fill()
        func label(_ text: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ color: NSColor = .black) { (text as NSString).draw(at: NSPoint(x: x, y: y), withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: color]) }
        label("PROJECT / WEEKLY NOTES", 80, 640, 18, .darkGray)
        label("Less friction. More clarity.", 80, 545, 46)
        label("Capture a moment. Make your point. Move on.", 80, 495, 24, .darkGray)
        NSColor.white.setFill(); NSBezierPath(roundedRect: NSRect(x: 80, y: 160, width: 1040, height: 265), xRadius: 18, yRadius: 18).fill()
        label("Ready for review", 115, 345, 30)
        label("1. Screenshot     2. Annotate     3. Share", 115, 290, 23, .darkGray)
        label("contact@example.com", 115, 205, 24, .darkGray)
        label("日本語の文字認識も、すぐに。", 80, 85, 28, .darkGray)
        NSGraphicsContext.restoreGraphicsState()
        return CaptureDocument(image: context.makeImage()!)
    }
}

@main
struct SnapLiteMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate(); app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
