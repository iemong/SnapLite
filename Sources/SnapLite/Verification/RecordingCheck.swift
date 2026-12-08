import AppKit
import AVFoundation
import SnapLiteCore

// Opt-in integration check: only records a solid-color fixture in a separate process.
@MainActor
enum RecordingCheck {
    static var fixtureWindow: NSWindow?

    static func fixture(at directory: URL) throws {
        guard let screen = NSScreen.main,
              let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32
        else {
            throw SnapLiteError(message: "No display")
        }

        let rect = CGRect(x: screen.frame.midX - 320, y: screen.frame.midY - 240, width: 640, height: 480)
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.level = .floating
        window.backgroundColor = NSColor(calibratedRed: 0.1, green: 0.8, blue: 0.2, alpha: 1)
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        fixtureWindow = window

        let data: [String: Any] = [
            "display": id,
            "screen": [screen.frame.minX, screen.frame.minY, screen.frame.width, screen.frame.height],
            "rect": [rect.minX + 80, rect.minY + 80, 480, 320],
            "scale": screen.backingScaleFactor,
        ]
        try JSONSerialization.data(withJSONObject: data)
            .write(to: directory.appendingPathComponent("fixture.json"))
    }

    static func run(at directory: URL) async throws {
        guard CGPreflightScreenCaptureAccess() else {
            throw SnapLiteError(
                message: "Screen recording permission is not granted; no recording was attempted."
            )
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let descriptor = directory.appendingPathComponent("fixture.json")
        try? FileManager.default.removeItem(at: descriptor)

        // SCContentFilter groups application instances by identity. Give the fixture
        // its own bundle ID so excluding SnapLite does not also exclude the fixture.
        let bundle = directory.appendingPathComponent("Fixture.app")
        let contents = bundle.appendingPathComponent("Contents")
        let executable = contents.appendingPathComponent("MacOS/RecordingFixture")
        try FileManager.default.createDirectory(
            at: executable.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? FileManager.default.removeItem(at: executable)
        try FileManager.default.copyItem(at: Bundle.main.executableURL!, to: executable)

        let info: [String: Any] = [
            "CFBundleIdentifier": "local.SnapLite.RecordingFixture",
            "CFBundleName": "RecordingFixture",
            "CFBundleExecutable": "RecordingFixture",
            "CFBundlePackageType": "APPL",
            "LSUIElement": true,
        ]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
            .write(to: contents.appendingPathComponent("Info.plist"))

        let sign = Process()
        sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        sign.arguments = ["--force", "--sign", "-", bundle.path]
        try sign.run()
        sign.waitUntilExit()
        guard sign.terminationStatus == 0 else {
            throw SnapLiteError(message: "Fixture signing failed")
        }

        let fixture = Process()
        fixture.executableURL = executable
        fixture.arguments = ["--recording-fixture", directory.path]
        try fixture.run()
        defer {
            if fixture.isRunning {
                fixture.terminate()
                fixture.waitUntilExit()
            }
            try? FileManager.default.removeItem(at: bundle)
        }

        for _ in 0..<30 {
            if FileManager.default.fileExists(atPath: descriptor.path) {
                break
            }
            try await Task.sleep(nanoseconds: 100_000_000)
        }

        let data = try JSONSerialization.jsonObject(with: Data(contentsOf: descriptor)) as! [String: Any]
        let screen = data["screen"] as! [Double]
        let rect = data["rect"] as! [Double]
        let region = RecordingRegion(
            displayID: (data["display"] as! NSNumber).uint32Value,
            screenFrame: CGRect(x: screen[0], y: screen[1], width: screen[2], height: screen[3]),
            rect: CGRect(x: rect[0], y: rect[1], width: rect[2], height: rect[3]),
            scale: data["scale"] as! Double
        )

        // A yellow SnapLite window inside the capture area must NOT appear in the video.
        let overlay = NSWindow(
            contentRect: region.rect.insetBy(dx: 100, dy: 100),
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        overlay.level = .screenSaver
        overlay.backgroundColor = .yellow
        overlay.isReleasedWhenClosed = false
        overlay.orderFrontRegardless()
        defer { overlay.close() }

        let output = directory.appendingPathComponent("region-check.mp4")
        try? FileManager.default.removeItem(at: output)
        let engine = RegionRecorder()
        try await engine.start(region: region, url: output)
        try await Task.sleep(nanoseconds: 2_500_000_000)
        try await engine.finish()
        try await RecordingFile.validate(output)

        let asset = AVURLAsset(url: output)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        let video = try await asset.loadTracks(withMediaType: .video)
        let size = try await video[0].load(.naturalSize)
        let duration = try await asset.load(.duration)
        guard audio.isEmpty, size == region.outputSize, duration.seconds >= 2 else {
            throw SnapLiteError(message: "Incorrect recording dimensions, duration, or audio tracks")
        }

        let generator = AVAssetImageGenerator(asset: asset)
        let (frame, _) = try await generator.image(at: CMTime(seconds: 1, preferredTimescale: 600))
        let bitmap = NSBitmapImageRep(cgImage: frame)
        try bitmap.representation(using: .png, properties: [:])!
            .write(to: directory.appendingPathComponent("recorded-frame.png"))

        for point in [
            (bitmap.pixelsWide / 2, bitmap.pixelsHigh / 2),
            (10, 10),
            (bitmap.pixelsWide - 10, bitmap.pixelsHigh - 10),
        ] {
            guard let color = bitmap.colorAt(x: point.0, y: point.1)?.usingColorSpace(.deviceRGB),
                  color.greenComponent > 0.6,
                  color.greenComponent - color.redComponent > 0.2,
                  color.greenComponent - color.blueComponent > 0.2
            else {
                throw SnapLiteError(
                    message: "Selection coordinates or SnapLite window exclusion did not match the green fixture"
                )
            }
        }

        try "PASS: region capture, \(Int(size.width))x\(Int(size.height)), \(duration.seconds)s, no audio, SnapLite overlay excluded\n"
            .write(to: directory.appendingPathComponent("recording-result.txt"), atomically: true, encoding: .utf8)
    }
}
