import AppKit
import SnapLiteCore
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let hotKeyManager = HotKeyManager()
    private let captureRunner = ScreenCaptureRunner()
    private let quickAccessController = QuickAccessOverlayController()
    private let pinnedManager = PinnedWindowManager()
    private let ocrWindowController = OCRResultWindowController()
    private let welcomeController = WelcomeWindowController()
    private let aiSettings = AISettings()
    private let historyStore = CaptureHistoryStore(directory: CaptureHistoryStore.defaultDirectory())

    private var statusItem: NSStatusItem!
    private var editors: [EditorController] = []
    private var settingsController: SettingsController?
    private var recordingController: RecordingController?
    private var keyMonitor: Any?
    private var ocrTask: Task<Void, Never>?
    private var recordItem: NSMenuItem!
    private var recordLabel: NSMenuItem!
    private var historyMenu: NSMenu!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        let mode: LaunchMode
        do {
            mode = try LaunchMode.parse(arguments: CommandLine.arguments)
        } catch {
            fputs("Launch error: \(error.localizedDescription)\n", stderr)
            exit(1)
        }

        if case let .recordingFixture(directory) = mode {
            do {
                try RecordingCheck.fixture(at: directory)
            } catch {
                exit(1)
            }
            return
        }

        configureChildCallbacks()
        buildMenus()
        registerShortcuts()

        if case let .recordingCheck(directory) = mode {
            Task { @MainActor in
                do {
                    try await RecordingCheck.run(at: directory)
                    print("Recording integration check passed")
                    NSApp.terminate(nil)
                } catch {
                    fputs("Recording check: \(error.localizedDescription)\n", stderr)
                    exit(1)
                }
            }
            return
        }

        installKeyMonitor()

        switch mode {
        case let .selfCheck(directory, touchGeneralPasteboard):
            do {
                let report = try SmokeCheck.run(
                    directory: directory,
                    touchGeneralPasteboard: touchGeneralPasteboard
                )
                if report.passed {
                    print("SnapLite self-check passed")
                    NSApp.terminate(nil)
                } else {
                    fputs("SnapLite self-check failed\n", stderr)
                    exit(1)
                }
            } catch {
                fputs("SnapLite self-check failed: \(error.localizedDescription)\n", stderr)
                exit(1)
            }
        case .demo:
            openEditor(DemoFixture.makeDocument())
        case .normal:
            showWelcome()
        case .recordingCheck, .recordingFixture:
            break
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        hotKeyManager.unregisterAll()
    }

    private func configureChildCallbacks() {
        let copyDocument: (CaptureDocument) -> Bool = { doc in
            guard let image = doc.rendered() else {
                return false
            }
            NSPasteboard.general.clearContents()
            return NSPasteboard.general.writeObjects([NSImage(cgImage: image, size: doc.size)])
        }

        let saveDocument: (CaptureDocument) -> Bool = { doc in
            NSApp.activate(ignoringOtherApps: true)
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            panel.nameFieldStringValue = "SnapLite-\(Int(Date().timeIntervalSince1970)).png"
            guard panel.runModal() == .OK, let url = panel.url else {
                return false
            }
            do {
                guard let data = doc.png() else {
                    throw CocoaError(.fileWriteUnknown)
                }
                try data.write(to: url, options: .atomic)
                return true
            } catch {
                showError("保存できませんでした", detail: error.localizedDescription)
                return false
            }
        }

        quickAccessController.onEdit = { [weak self] doc in self?.openEditor(doc) }
        quickAccessController.onOCR = { [weak self] doc in self?.recognize(doc) }
        quickAccessController.onCopy = copyDocument
        quickAccessController.onSave = saveDocument
        quickAccessController.onPin = { [weak self] doc in self?.pinDocument(doc) }

        pinnedManager.onCopy = copyDocument
        pinnedManager.onSave = saveDocument
        pinnedManager.onEdit = { [weak self] doc in self?.openEditor(doc) }
        pinnedManager.onOCR = { [weak self] doc in self?.recognize(doc) }

        welcomeController.onCaptureRegion = { [weak self] in self?.captureRegion() }
        welcomeController.onStartRecording = { [weak self] in self?.startRecording() }
        welcomeController.onCaptureOCR = { [weak self] in self?.captureOCR() }
        welcomeController.onImportImage = { [weak self] in self?.importImage() }
        welcomeController.onShowSettings = { [weak self] in self?.showSettings() }
    }

    private func buildMenus() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        main.addItem(appItem)

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "SnapLiteを終了", action: #selector(quit), keyEquivalent: "q").target = self
        appItem.submenu = appMenu

        let editItem = NSMenuItem(title: "編集", action: nil, keyEquivalent: "")
        main.addItem(editItem)
        let edit = NSMenu(title: "編集")
        editItem.submenu = edit
        for (title, action, key) in [
            ("切り取り", "cut:", "x"),
            ("コピー", "copy:", "c"),
            ("貼り付け", "paste:", "v"),
            ("すべて選択", "selectAll:", "a"),
        ] {
            edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        NSApp.mainMenu = main

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = NSImage(systemSymbolName: "viewfinder", accessibilityDescription: "SnapLite")

        let menu = NSMenu()
        func add(_ title: String, _ action: Selector, _ key: String = "") -> NSMenuItem {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.target = self
            return item
        }

        _ = add("範囲を撮影    ⌃⇧⌘4", #selector(captureRegion))
        _ = add("ウィンドウを撮影    ⌃⇧⌘5", #selector(captureWindow))
        _ = add("全画面を撮影", #selector(captureScreen))
        menu.addItem(.separator())
        recordItem = add("画面を録画…    ⌃⇧⌘7", #selector(startRecording))
        recordLabel = add("録画を停止して保存", #selector(stopRecording))
        recordLabel.isHidden = true
        menu.addItem(.separator())
        _ = add("範囲から文字を認識    ⌃⇧⌘6", #selector(captureOCR))
        _ = add("画像を開く…", #selector(importImage))
        menu.addItem(.separator())

        historyMenu = NSMenu(title: "最近の撮影")
        let historyItem = menu.addItem(withTitle: "最近の撮影", action: nil, keyEquivalent: "")
        historyItem.submenu = historyMenu
        rebuildHistoryMenu()

        _ = add("ピン留めをすべて閉じる", #selector(closeAllPinned))
        menu.addItem(.separator())
        _ = add("AI / OCR 設定…", #selector(showSettings), ",")
        _ = add("使い方", #selector(showWelcome))
        _ = add("終了", #selector(quit), "q")
        statusItem.menu = menu
    }

    private func rebuildHistoryMenu() {
        guard let historyMenu else {
            return
        }
        historyMenu.removeAllItems()
        let entries = historyStore.entries()
        if entries.isEmpty {
            let empty = historyMenu.addItem(withTitle: "履歴はありません", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            return
        }

        let formatter = DateFormatter()
        formatter.dateFormat = "MM/dd HH:mm"

        for (index, entry) in entries.prefix(10).enumerated() {
            let title = "\(formatter.string(from: entry.createdAt))  ·  \(entry.width) × \(entry.height)"
            let item = historyMenu.addItem(
                withTitle: title,
                action: #selector(openHistoryEntry(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.tag = index
            item.representedObject = entry.id.uuidString
        }
        historyMenu.addItem(.separator())
        let clearItem = historyMenu.addItem(withTitle: "履歴をクリア", action: #selector(clearHistory), keyEquivalent: "")
        clearItem.target = self
    }

    @objc private func openHistoryEntry(_ sender: NSMenuItem) {
        guard let idString = sender.representedObject as? String,
              let uuid = UUID(uuidString: idString),
              let entry = historyStore.entries().first(where: { $0.id == uuid }),
              let doc = historyStore.loadDocument(for: entry)
        else {
            showError("履歴の画像を読み込めませんでした")
            rebuildHistoryMenu()
            return
        }
        quickAccessController.show(document: doc)
    }

    @objc private func clearHistory() {
        try? historyStore.clear()
        rebuildHistoryMenu()
    }

    @objc private func closeAllPinned() {
        pinnedManager.closeAll()
    }

    private func registerShortcuts() {
        hotKeyManager.register { [weak self] action in
            guard let self else {
                return
            }
            switch action {
            case .captureRegion:
                self.captureRegion()
            case .captureWindow:
                self.captureWindow()
            case .captureOCR:
                self.captureOCR()
            case .startRecording:
                self.startRecording()
            }
        }
    }

    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else {
                return event
            }
            if self.pinnedManager.handleKeyDown(event) {
                return nil
            }
            guard let editor = self.editors.first(where: { $0.window == NSApp.keyWindow }),
                  !(NSApp.keyWindow?.firstResponder is NSText)
            else {
                return event
            }
            if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "c" {
                editor.copyImageAction()
                return nil
            }
            if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "s" {
                editor.saveImage()
                return nil
            }
            if event.modifierFlags.contains(.command), event.charactersIgnoringModifiers == "z" {
                if event.modifierFlags.contains(.shift) {
                    editor.redoMark()
                } else {
                    editor.undoMark()
                }
                return nil
            }
            if event.keyCode == 51 || event.keyCode == 117 {
                if editor.canvas.deleteSelectedMark() {
                    return nil
                }
            }
            if event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
               let chars = event.charactersIgnoringModifiers?.lowercased()
            {
                if chars == "v" {
                    editor.selectTool(.select)
                    return nil
                }
                if chars == "i" {
                    editor.toggleInstructionPanel()
                    return nil
                }
                if let number = Int(chars), (1...7).contains(number),
                   let tool = Tool(rawValue: number)
                {
                    editor.selectTool(tool)
                    return nil
                }
            }
            return event
        }
    }

    @objc func captureRegion() {
        capture(arguments: ["-i", "-s"])
    }

    @objc func captureWindow() {
        capture(arguments: ["-i", "-w", "-o"])
    }

    @objc func captureScreen() {
        capture(arguments: ["-m"])
    }

    @objc func captureOCR() {
        capture(arguments: ["-i", "-s"], ocr: true)
    }

    private func capture(arguments: [String], ocr: Bool = false) {
        guard !captureRunner.isCapturing, recordingController == nil else {
            NSSound.beep()
            return
        }
        captureRunner.capture(arguments: arguments) { [weak self] image in
            guard let self, let image else {
                return
            }
            let doc = CaptureDocument(image: image)
            _ = try? self.historyStore.record(document: doc)
            self.rebuildHistoryMenu()

            if ocr {
                self.recognize(doc)
            } else {
                self.quickAccessController.show(document: doc)
            }
        }
    }

    func pinDocument(_ document: CaptureDocument) {
        NSApp.unhide(nil)
        pinnedManager.pin(document: document)
    }

    func openEditor(_ document: CaptureDocument) {
        let editor = EditorController(document: document, aiSettings: aiSettings)
        editor.onOCR = { [weak self, weak editor] in
            if let doc = editor?.captureDocument {
                self?.recognize(doc)
            }
        }
        editor.onPin = { [weak self] doc in
            self?.pinDocument(doc)
        }
        editor.onOpenSettings = { [weak self] in
            self?.showSettings()
        }
        editor.onClose = { [weak self, weak editor] in
            self?.editors.removeAll { $0 === editor }
        }
        editors.append(editor)
        NSApp.activate(ignoringOtherApps: true)
        editor.showWindow(nil)
    }

    @objc func importImage() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .tiff, .heic]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK,
              let url = panel.url,
              let image = NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        else {
            return
        }
        openEditor(CaptureDocument(image: image))
    }

    @objc func showSettings() {
        if settingsController == nil {
            settingsController = SettingsController(aiSettings: aiSettings)
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsController?.showWindow(nil)
    }

    @objc func startRecording() {
        guard !captureRunner.isCapturing, recordingController == nil else {
            NSSound.beep()
            return
        }
        guard captureRunner.ensureAccess() else {
            return
        }
        let controller = RecordingController()
        recordingController = controller
        controller.onState = { [weak self] title, active in
            self?.statusItem.button?.title = " " + title
            self?.recordLabel.isHidden = !active
            self?.recordItem.isHidden = true
        }
        controller.onClose = { [weak self] in
            self?.recordingController = nil
            self?.recordItem.isHidden = false
            self?.recordLabel.isHidden = true
            self?.statusItem.button?.title = ""
        }
        controller.present()
    }

    @objc func stopRecording() {
        recordingController?.stop()
    }

    private func recognize(_ document: CaptureDocument) {
        guard ocrTask == nil else {
            ocrWindowController.bringToFront()
            return
        }

        let config = aiSettings.configuration
        let remote = (config.provider != .localOnly)
        let key: String
        do {
            key = remote ? (try KeychainSecretStore.forProvider(config.provider).read() ?? "") : ""
            if config.provider.requiresAPIKey && key.isEmpty {
                showSettings()
                return
            }
        } catch {
            showError("APIキーを読み取れませんでした", detail: error.localizedDescription)
            return
        }

        guard let image = document.rendered(), let png = document.png() else {
            return
        }

        ocrWindowController.showLoading(remote: remote)
        ocrTask = Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            defer { self.ocrTask = nil }
            do {
                let result: String
                if remote {
                    result = try await AIClient.recognizeText(png: png, config: config, apiKey: key)
                } else {
                    result = try await Task.detached { try OCRService.local(image) }.value
                }
                self.ocrWindowController.showResult(result, remote: remote)
            } catch {
                self.ocrWindowController.showError(error.localizedDescription)
            }
        }
    }

    @objc func showWelcome() {
        welcomeController.show()
    }

    @objc func quit() {
        if recordingController != nil {
            showError("録画パネルで停止・保存、またはキャンセルしてから終了してください")
            return
        }
        NSApp.terminate(nil)
    }
}
