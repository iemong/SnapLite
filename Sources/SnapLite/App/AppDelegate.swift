import AppKit
import SnapLiteCore
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let hotKeyManager = HotKeyManager()
    private let captureRunner = ScreenCaptureRunner()
    private let previewController = PreviewPanelController()
    private let ocrWindowController = OCRResultWindowController()
    private let welcomeController = WelcomeWindowController()
    private let ocrSettings = OCRSettings()
    private let secretStore: SecretStore = KeychainSecretStore()

    private var statusItem: NSStatusItem!
    private var editors: [EditorController] = []
    private var settingsController: SettingsController?
    private var recordingController: RecordingController?
    private var keyMonitor: Any?
    private var ocrTask: Task<Void, Never>?
    private var recordItem: NSMenuItem!
    private var recordLabel: NSMenuItem!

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

        installEditorKeyMonitor()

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
        previewController.onEdit = { [weak self] doc in
            self?.openEditor(doc)
        }
        previewController.onOCR = { [weak self] doc in
            self?.recognize(doc)
        }
        previewController.onCopy = { doc in
            guard let image = doc.rendered() else {
                return false
            }
            NSPasteboard.general.clearContents()
            return NSPasteboard.general.writeObjects([NSImage(cgImage: image, size: doc.size)])
        }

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
        recordItem = add("画面を録画…", #selector(startRecording))
        recordLabel = add("録画を停止して保存", #selector(stopRecording))
        recordLabel.isHidden = true
        menu.addItem(.separator())
        _ = add("範囲から文字を認識    ⌃⇧⌘6", #selector(captureOCR))
        _ = add("画像を開く…", #selector(importImage))
        menu.addItem(.separator())
        _ = add("設定…", #selector(showSettings), ",")
        _ = add("使い方", #selector(showWelcome))
        _ = add("終了", #selector(quit), "q")
        statusItem.menu = menu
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
            }
        }
    }

    private func installEditorKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self,
                  let editor = self.editors.first(where: { $0.window == NSApp.keyWindow }),
                  !(NSApp.keyWindow?.firstResponder is NSTextView)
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
            if event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
               let chars = event.characters,
               let number = Int(chars),
               (1...Tool.allCases.count).contains(number)
            {
                editor.tools.selectedSegment = number - 1
                editor.toolChanged()
                return nil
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
            if ocr {
                self.recognize(doc)
            } else {
                self.previewController.show(document: doc)
            }
        }
    }

    func openEditor(_ document: CaptureDocument) {
        let editor = EditorController(document: document)
        editor.onOCR = { [weak self, weak editor] in
            if let doc = editor?.captureDocument {
                self?.recognize(doc)
            }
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
            settingsController = SettingsController(settings: ocrSettings, secretStore: secretStore)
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
        let remote = ocrSettings.provider == .gemini
        let key: String
        do {
            key = remote ? (try secretStore.read() ?? "") : ""
            if remote && key.isEmpty {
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
        let model = ocrSettings.geminiModel
        ocrTask = Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            defer { self.ocrTask = nil }
            do {
                let result: String
                if remote {
                    result = try await OCRService.gemini(png: png, key: key, model: model)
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
