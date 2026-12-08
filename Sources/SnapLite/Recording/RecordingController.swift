import AppKit
import SnapLiteCore
import UniformTypeIdentifiers

final class RecordingController: NSObject {
    enum State {
        case selecting
        case ready
        case countdown
        case starting
        case recording
        case finishing
        case completed
        case closed
    }

    private(set) var state: State = .selecting
    private var hiddenWindows: [NSWindow] = []
    private var overlays: [(NSScreen, SelectionWindow, RegionSelectionView)] = []
    private(set) var panel: NSPanel!

    private let heading = NSTextField(labelWithString: "録画する範囲をドラッグ")
    private let detail = NSTextField(labelWithString: "画面のみ · 音声なし · Escでキャンセル")
    private var primary: NSButton!
    private var secondary: NSButton!
    private var cancel: NSButton!

    private var region: RecordingRegion?
    private var engine: RegionRecorder?
    private var timer: Timer?
    private var started: Date?
    private var output: URL?

    var onClose: (() -> Void)?
    var onState: ((String, Bool) -> Void)?

    func present() {
        NSApp.unhide(nil)
        hiddenWindows = NSApp.windows.filter(\.isVisible)
        hiddenWindows.forEach { $0.orderOut(nil) }

        for screen in NSScreen.screens {
            let window = SelectionWindow(
                contentRect: screen.frame,
                styleMask: .borderless,
                backing: .buffered,
                defer: false
            )
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = false
            window.level = .screenSaver
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            window.isReleasedWhenClosed = false

            let view = RegionSelectionView(frame: CGRect(origin: .zero, size: screen.frame.size))
            window.contentView = view
            view.setAccessibilityLabel("録画範囲。ドラッグして選択、Escでキャンセル")
            view.onSelection = { [weak self, weak screen] rect in
                if let screen {
                    self?.select(rect, screen: screen)
                }
            }
            view.onCancel = { [weak self] in
                self?.cancelAction()
            }
            overlays.append((screen, window, view))
        }

        buildPanel()
        NSApp.unhide(nil)
        for (_, window, _) in overlays {
            window.makeKeyAndOrderFront(nil)
        }
        panel.orderFrontRegardless()
        NSApp.activate(ignoringOtherApps: true)
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) {
            positionPanel(screen: screen, selection: nil)
        }
        onState?("範囲選択", false)
    }

    private func buildPanel() {
        panel = NSPanel(
            contentRect: CGRect(x: 0, y: 0, width: 510, height: 118),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isReleasedWhenClosed = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 1)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.appearance = NSAppearance(named: .darkAqua)

        let root = NSVisualEffectView()
        root.material = .hudWindow
        root.state = .active
        root.wantsLayer = true
        root.layer?.cornerRadius = 16
        root.layer?.masksToBounds = true
        panel.contentView = root

        heading.font = .monospacedDigitSystemFont(ofSize: 17, weight: .semibold)
        detail.font = .systemFont(ofSize: 12)
        detail.textColor = .secondaryLabelColor

        primary = actionButton("録画を開始", "record.circle.fill", target: self, action: #selector(primaryAction))
        primary.bezelColor = .systemRed
        primary.isEnabled = false

        secondary = actionButton("範囲を選び直す", "viewfinder", target: self, action: #selector(reselect))
        secondary.isEnabled = false

        cancel = actionButton("キャンセル", "xmark", target: self, action: #selector(cancelAction))

        let buttons = NSStackView(views: [cancel, secondary, primary])
        buttons.spacing = 10

        for view in [heading, detail, buttons] {
            view.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(view)
        }

        NSLayoutConstraint.activate([
            heading.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 20),
            heading.topAnchor.constraint(equalTo: root.topAnchor, constant: 16),

            detail.leadingAnchor.constraint(equalTo: heading.leadingAnchor),
            detail.topAnchor.constraint(equalTo: heading.bottomAnchor, constant: 5),

            buttons.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            buttons.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14),
        ])
    }

    func select(_ local: CGRect, screen: NSScreen) {
        guard state == .selecting || state == .ready else {
            return
        }
        for (other, _, view) in overlays where other != screen {
            view.selection = .zero
            view.needsDisplay = true
        }
        let minSize = RecordingRegion.minimumSelectionSize
        guard local.width >= minSize,
              local.height >= minSize,
              let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32
        else {
            region = nil
            state = .selecting
            primary.isEnabled = false
            heading.stringValue = "\(Int(minSize)) × \(Int(minSize))以上の範囲を選択"
            return
        }

        region = RecordingRegion(
            displayID: id,
            screenFrame: screen.frame,
            rect: local.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY),
            scale: screen.backingScaleFactor
        )
        state = .ready
        heading.stringValue = "\(Int(local.width)) × \(Int(local.height)) の範囲を録画"
        detail.stringValue = "画面のみ · 音声なし · 開始まで3秒"
        primary.isEnabled = true
        secondary.isEnabled = true
        positionPanel(screen: screen, selection: region?.rect)
    }

    private func positionPanel(screen: NSScreen, selection: CGRect?) {
        let visible = screen.visibleFrame
        let x = min(max((selection?.midX ?? visible.midX) - 255, visible.minX + 12), visible.maxX - 522)
        var y = selection.map { $0.minY - 132 } ?? (visible.minY + 40)
        if y < visible.minY + 12 {
            y = min((selection?.maxY ?? visible.minY) + 14, visible.maxY - 130)
        }
        panel.setFrameOrigin(CGPoint(x: x, y: y))
    }

    @objc func reselect() {
        if state == .completed, let output {
            NSWorkspace.shared.open(output)
            return
        }
        guard state == .ready else {
            return
        }
        region = nil
        state = .selecting
        heading.stringValue = "録画する範囲をドラッグ"
        primary.isEnabled = false
        secondary.isEnabled = false
        for (_, _, view) in overlays {
            view.selection = .zero
            view.needsDisplay = true
        }
    }

    @objc func primaryAction() {
        switch state {
        case .ready:
            countdown()
        case .recording:
            stop()
        case .completed:
            save()
        default:
            break
        }
    }

    private func countdown() {
        guard region != nil else {
            return
        }
        state = .countdown
        primary.isEnabled = false
        secondary.isEnabled = false
        overlays.forEach { $0.2.locked = true }

        var count = 3
        heading.stringValue = "\(count) 秒後に録画を開始"
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] timer in
            guard let self else {
                timer.invalidate()
                return
            }
            count -= 1
            if count == 0 {
                timer.invalidate()
                self.timer = nil
                self.begin()
            } else {
                self.heading.stringValue = "\(count) 秒後に録画を開始"
            }
        }
    }

    private func begin() {
        guard let region, state == .countdown else {
            return
        }
        state = .starting
        cancel.isEnabled = false
        heading.stringValue = "録画を準備中…"
        for (_, window, view) in overlays {
            window.ignoresMouseEvents = true
            view.recording = true
            view.needsDisplay = true
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("SnapLite-\(UUID().uuidString).mp4")
        output = url
        let engine = RegionRecorder()
        self.engine = engine

        engine.onFirstFrame = { [weak self] in
            guard let self, self.state == .starting else {
                return
            }
            self.timer?.invalidate()
            self.state = .recording
            self.started = Date()
            self.primary.title = "停止"
            self.primary.setAccessibilityLabel("録画を停止")
            self.primary.image = NSImage(systemSymbolName: "stop.fill", accessibilityDescription: "録画を停止")
            self.primary.isEnabled = true
            self.cancel.isHidden = true
            self.secondary.isHidden = true
            self.detail.stringValue = "選択範囲のみ · 操作パネルは映像に入りません"
            self.onState?("REC", true)
            self.tick()
            self.timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                self?.tick()
            }
        }
        engine.onFailure = { [weak self] error in
            self?.failed(error)
        }

        Task { @MainActor in
            do {
                try await engine.start(region: region, url: url)
                if self.state == .starting {
                    self.armStartTimeout()
                }
            } catch {
                self.failed(error)
            }
        }
    }

    private func armStartTimeout() {
        timer = Timer.scheduledTimer(
            timeInterval: 10,
            target: self,
            selector: #selector(startTimedOut),
            userInfo: nil,
            repeats: false
        )
    }

    @objc private func startTimedOut() {
        failed(SnapLiteError(message: "画面から映像が届きませんでした。画面収録の許可を確認してください。"))
    }

    private func tick() {
        let elapsed = max(0, Int(Date().timeIntervalSince(started ?? Date())))
        heading.stringValue = String(format: "● 録画中   %02d:%02d", elapsed / 60, elapsed % 60)
    }

    func stop() {
        guard state == .recording else {
            return
        }
        state = .finishing
        timer?.invalidate()
        primary.isEnabled = false
        engine?.onFailure = nil
        heading.stringValue = "録画を仕上げています…"
        onState?("保存準備", false)

        Task { @MainActor in
            do {
                try await engine?.finish()
                guard let output else {
                    throw SnapLiteError(message: "録画ファイルが見つかりません")
                }
                try await RecordingFile.validate(output)
                engine = nil
                overlays.forEach { $0.1.close() }
                overlays.removeAll()
                state = .completed
                heading.stringValue = "録画ができました"
                detail.stringValue = "MP4 · 保存先を選んでください"
                primary.title = "保存…"
                primary.setAccessibilityLabel("録画を保存")
                primary.image = NSImage(systemSymbolName: "square.and.arrow.down", accessibilityDescription: "保存")
                primary.isEnabled = true
                secondary.title = "再生"
                secondary.setAccessibilityLabel("録画を再生")
                secondary.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: "再生")
                secondary.isHidden = false
                secondary.isEnabled = true
                cancel.title = "破棄"
                cancel.setAccessibilityLabel("録画を破棄")
                cancel.isHidden = false
                cancel.isEnabled = true
                onState?("保存待ち", false)
            } catch {
                failed(error)
            }
        }
    }

    private func failed(_ error: Error) {
        guard state != .closed, state != .finishing || engine != nil else {
            return
        }
        timer?.invalidate()
        state = .finishing
        primary.isEnabled = false
        let engine = self.engine
        engine?.onFailure = nil
        self.engine = nil

        Task { @MainActor in
            _ = try? await engine?.finish()
            let recovery = output.map { "\n作業ファイル: \($0.path)" } ?? ""
            close()
            showError("録画できませんでした", detail: error.localizedDescription + recovery)
        }
    }

    private func save() {
        guard let output else {
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        let save = NSSavePanel()
        save.allowedContentTypes = [.mpeg4Movie]
        save.nameFieldStringValue = "SnapLite-\(Int(Date().timeIntervalSince1970)).mp4"
        // Do not let the floating HUD obscure the save dialog.
        panel.orderOut(nil)
        if save.runModal() == .OK, let destination = save.url {
            do {
                try RecordingFile.save(output, to: destination)
                self.output = nil
                close()
                NSWorkspace.shared.activateFileViewerSelecting([destination])
            } catch {
                panel.orderFrontRegardless()
                showError("保存できませんでした", detail: error.localizedDescription)
            }
        } else {
            panel.orderFrontRegardless()
        }
    }

    @objc func cancelAction() {
        guard [.selecting, .ready, .countdown, .completed].contains(state) else {
            return
        }
        if state == .completed, let output {
            panel.orderOut(nil)
            let alert = NSAlert()
            alert.messageText = "この録画を破棄しますか？"
            alert.informativeText = "保存していない録画が削除されます。"
            alert.addButton(withTitle: "録画に戻る")
            alert.addButton(withTitle: "破棄")
            guard alert.runModal() == .alertSecondButtonReturn else {
                panel.orderFrontRegardless()
                return
            }
            try? FileManager.default.removeItem(at: output)
        }
        close()
    }

    private func close() {
        timer?.invalidate()
        timer = nil
        state = .closed
        overlays.forEach { $0.1.close() }
        overlays.removeAll()
        panel?.close()
        hiddenWindows.forEach { $0.orderFront(nil) }
        hiddenWindows.removeAll()
        onClose?()
    }
}
