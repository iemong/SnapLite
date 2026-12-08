import AppKit
import Foundation
import SnapLiteCore

@main
struct SnapLiteCLI {
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let subcommand = args.first else {
            printUsage()
            exit(0)
        }

        let rest = Array(args.dropFirst())
        do {
            switch subcommand {
            case "help", "--help", "-h":
                printUsage()
            case "schema":
                try runSchema(args: rest)
            case "inspect":
                try runInspect(args: rest)
            case "annotate":
                try runAnnotate(args: rest)
            case "ocr":
                try await runOCR(args: rest)
            case "brief":
                try await runBrief(args: rest)
            case "capture":
                try runCapture(args: rest)
            default:
                throw SnapLiteError(message: "不明なサブコマンドです: \(subcommand)。'snaplite help' を参照してください。")
            }
        } catch {
            let message = error.localizedDescription
            fputs("Error: \(message)\n", stderr)
            exit(1)
        }
    }

    private static func printUsage() {
        let text = """
        snaplite — SnapLite AI & Automation CLI

        USAGE:
          snaplite <subcommand> [options]

        SUBCOMMANDS:
          inspect <image> [--ocr]
              画像のピクセルサイズと（--ocr 指定時）Apple Vision OCR 座標を JSON 出力します。

          annotate <input> --out <output> [options]
              宣言的 JSON (--spec / --stdin) またはクイックフラグで注釈・切り抜き・背景を描画します。
              Quick flags:
                --rect x,y,w,h[,color[,width]]
                --arrow x1,y1,x2,y2[,color[,width]]
                --highlight x,y,w,h[,color]
                --counter x,y[,color[,number]]
                --text x,y,label[,color]
                --pixelate x,y,w,h
                --crop x,y,w,h
                --background preset[,padding[,radius]]
                --origin top-left|bottom-left   (default: top-left)
                --units pixels|normalized       (default: pixels)

          ocr <image> [--provider local|ollama|openai|claude|gemini] [--endpoint URL] [--model ID] [--api-key-env VAR] [--json]
              ローカル (Apple Vision)、Local LLM (Ollama/LM Studio)、または BYOK AI で文字認識します。

          brief <image> --note <text> [--spec file.json] [--out file.md] [--with-ocr] [--ai] [--provider ...] [--endpoint ...] [--model ...] [--api-key-env VAR]
              スクリーンショットとメモ・注釈から Markdown 指示書を生成します。

          capture --out <output.png> [--mode region|window|screen]
              screencapture を呼び出してスクリーンショットを保存します。

          schema [--format json-schema|anthropic]
              AnnotationSpec の JSON Schema または Claude Tool Use 定義を出力します。
        """
        print(text)
    }

    // MARK: - schema

    private static func runSchema(args: [String]) throws {
        let format = (try optionValue("--format", in: args) ?? "json-schema").lowercased()
        switch format {
        case "json-schema", "json":
            print(AnnotationSpec.jsonSchema())
        case "anthropic", "claude":
            print(AnnotationSpec.anthropicToolDefinitions())
        default:
            throw SnapLiteError(message: "未対応の --format です: \(format) (json-schema | anthropic)")
        }
    }

    // MARK: - inspect

    private static func runInspect(args: [String]) throws {
        guard let imagePath = positionalArgs(in: args, valueFlags: []).first else {
            throw SnapLiteError(message: "inspect には画像ファイルパスの指定が必要です。")
        }
        let doc = try loadDocument(from: imagePath)
        let runOCR = args.contains("--ocr")

        var payload: [String: Any] = [
            "path": imagePath,
            "width": doc.image.width,
            "height": doc.image.height,
            "coordinateOrigin": "top-left",
            "units": "pixels",
        ]

        if runOCR {
            let blocks = try OCRService.localDetailed(doc.image)
            payload["ocrText"] = blocks.map(\.text).joined(separator: "\n")
            let encodedBlocks = try JSONEncoder().encode(blocks)
            payload["ocrBlocks"] = try JSONSerialization.jsonObject(with: encodedBlocks)
        }

        try printJSON(payload)
    }

    // MARK: - annotate

    private static func runAnnotate(args: [String]) throws {
        let valueFlags: Set<String> = [
            "--out", "--spec", "--origin", "--units",
            "--rect", "--arrow", "--highlight", "--counter", "--text", "--pixelate",
            "--crop", "--background",
        ]
        guard let inputPath = positionalArgs(in: args, valueFlags: valueFlags).first else {
            throw SnapLiteError(message: "annotate には入力画像パスが必要です。")
        }
        guard let outputPath = try optionValue("--out", in: args) else {
            throw SnapLiteError(message: "annotate には --out <output.png> が必要です。")
        }

        var spec = AnnotationSpec()
        if let specPath = try optionValue("--spec", in: args) {
            let data = try Data(contentsOf: URL(fileURLWithPath: specPath))
            spec = try JSONDecoder().decode(AnnotationSpec.self, from: data)
        } else if args.contains("--stdin") {
            let stdinData = FileHandle.standardInput.readDataToEndOfFile()
            guard !stdinData.isEmpty else {
                throw SnapLiteError(message: "--stdin から JSON が読み取れませんでした。")
            }
            spec = try JSONDecoder().decode(AnnotationSpec.self, from: stdinData)
        }

        if let rawOrigin = try optionValue("--origin", in: args) {
            guard let parsed = AnnotationSpec.CoordinateOrigin(rawValue: rawOrigin) else {
                throw SnapLiteError(message: "不正な --origin です: \(rawOrigin)")
            }
            spec.origin = parsed
        }
        if let rawUnits = try optionValue("--units", in: args) {
            guard let parsed = AnnotationSpec.CoordinateUnits(rawValue: rawUnits) else {
                throw SnapLiteError(message: "不正な --units です: \(rawUnits)")
            }
            spec.units = parsed
        }

        try appendQuickFlags(from: args, to: &spec)

        let doc = try loadDocument(from: inputPath)
        try spec.apply(to: doc)

        guard let pngData = doc.png() else {
            throw SnapLiteError(message: "PNG エンコードに失敗しました。")
        }
        let outputURL = URL(fileURLWithPath: outputPath)
        try FileManager.default.createDirectory(
            at: outputURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try pngData.write(to: outputURL, options: .atomic)

        try printJSON([
            "output": outputPath,
            "width": Int(round(doc.outputSize.width)),
            "height": Int(round(doc.outputSize.height)),
            "annotationCount": doc.marks.count,
            "cropped": doc.cropRect != nil,
            "background": doc.background.preset.rawValue,
        ])
    }

    private static func appendQuickFlags(from args: [String], to spec: inout AnnotationSpec) throws {
        var i = 0
        while i < args.count {
            let flag = args[i]
            switch flag {
            case "--rect":
                let value = try nextValue(after: i, in: args, flag: flag)
                let parts = value.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
                guard parts.count >= 4 else {
                    throw SnapLiteError(message: "--rect は x,y,w,h[,color[,width]] 形式で指定してください")
                }
                spec.annotations.append(.init(
                    kind: "rect",
                    x: try parseDouble(parts[0], label: "x"),
                    y: try parseDouble(parts[1], label: "y"),
                    width: try parseDouble(parts[2], label: "w"),
                    height: try parseDouble(parts[3], label: "h"),
                    color: parts.count > 4 && !parts[4].isEmpty ? parts[4] : nil,
                    strokeWidth: parts.count > 5 ? try parseDouble(parts[5], label: "width") : nil
                ))
                i += 2

            case "--arrow":
                let value = try nextValue(after: i, in: args, flag: flag)
                let parts = value.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
                guard parts.count >= 4 else {
                    throw SnapLiteError(message: "--arrow は x1,y1,x2,y2[,color[,width]] 形式で指定してください")
                }
                spec.annotations.append(.init(
                    kind: "arrow",
                    from: .init(x: try parseDouble(parts[0], label: "x1"), y: try parseDouble(parts[1], label: "y1")),
                    to: .init(x: try parseDouble(parts[2], label: "x2"), y: try parseDouble(parts[3], label: "y2")),
                    color: parts.count > 4 && !parts[4].isEmpty ? parts[4] : nil,
                    strokeWidth: parts.count > 5 ? try parseDouble(parts[5], label: "width") : nil
                ))
                i += 2

            case "--highlight":
                let value = try nextValue(after: i, in: args, flag: flag)
                let parts = value.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
                guard parts.count >= 4 else {
                    throw SnapLiteError(message: "--highlight は x,y,w,h[,color] 形式で指定してください")
                }
                spec.annotations.append(.init(
                    kind: "highlight",
                    x: try parseDouble(parts[0], label: "x"),
                    y: try parseDouble(parts[1], label: "y"),
                    width: try parseDouble(parts[2], label: "w"),
                    height: try parseDouble(parts[3], label: "h"),
                    color: parts.count > 4 && !parts[4].isEmpty ? parts[4] : nil
                ))
                i += 2

            case "--pixelate":
                let value = try nextValue(after: i, in: args, flag: flag)
                let parts = value.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
                guard parts.count >= 4 else {
                    throw SnapLiteError(message: "--pixelate は x,y,w,h 形式で指定してください")
                }
                spec.annotations.append(.init(
                    kind: "pixelate",
                    x: try parseDouble(parts[0], label: "x"),
                    y: try parseDouble(parts[1], label: "y"),
                    width: try parseDouble(parts[2], label: "w"),
                    height: try parseDouble(parts[3], label: "h")
                ))
                i += 2

            case "--counter":
                let value = try nextValue(after: i, in: args, flag: flag)
                let parts = value.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
                guard parts.count >= 2 else {
                    throw SnapLiteError(message: "--counter は x,y[,color[,number]] 形式で指定してください")
                }
                let number: Int? = if parts.count > 3, !parts[3].isEmpty {
                    Int(parts[3])
                } else {
                    nil
                }
                spec.annotations.append(.init(
                    kind: "counter",
                    x: try parseDouble(parts[0], label: "x"),
                    y: try parseDouble(parts[1], label: "y"),
                    number: number,
                    color: parts.count > 2 && !parts[2].isEmpty ? parts[2] : nil
                ))
                i += 2

            case "--text":
                let value = try nextValue(after: i, in: args, flag: flag)
                let parts = value.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
                guard parts.count >= 3 else {
                    throw SnapLiteError(message: "--text は x,y,label[,color] 形式で指定してください")
                }
                spec.annotations.append(.init(
                    kind: "text",
                    x: try parseDouble(parts[0], label: "x"),
                    y: try parseDouble(parts[1], label: "y"),
                    text: parts[2],
                    color: parts.count > 3 && !parts[3].isEmpty ? parts[3] : nil
                ))
                i += 2

            case "--crop":
                let value = try nextValue(after: i, in: args, flag: flag)
                let parts = value.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
                guard parts.count >= 4 else {
                    throw SnapLiteError(message: "--crop は x,y,w,h 形式で指定してください")
                }
                spec.crop = .init(
                    x: try parseDouble(parts[0], label: "x"),
                    y: try parseDouble(parts[1], label: "y"),
                    width: try parseDouble(parts[2], label: "w"),
                    height: try parseDouble(parts[3], label: "h")
                )
                i += 2

            case "--background":
                let value = try nextValue(after: i, in: args, flag: flag)
                let parts = value.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
                guard let preset = parts.first, !preset.isEmpty else {
                    throw SnapLiteError(message: "--background は preset[,padding[,radius]] 形式で指定してください")
                }
                spec.background = .init(
                    preset: preset,
                    padding: parts.count > 1 && !parts[1].isEmpty ? try parseDouble(parts[1], label: "padding") : nil,
                    cornerRadius: parts.count > 2 && !parts[2].isEmpty ? try parseDouble(parts[2], label: "radius") : nil,
                    shadow: true
                )
                i += 2

            default:
                i += 1
            }
        }
    }

    // MARK: - ocr

    private static func runOCR(args: [String]) async throws {
        let valueFlags: Set<String> = ["--provider", "--endpoint", "--model", "--api-key-env"]
        guard let imagePath = positionalArgs(in: args, valueFlags: valueFlags).first else {
            throw SnapLiteError(message: "ocr には画像ファイルパスの指定が必要です。")
        }
        let doc = try loadDocument(from: imagePath)
        let config = try resolveAIConfig(args: args, defaultToLocal: true)
        let asJSON = args.contains("--json")

        if config.provider == .localOnly {
            let blocks = try OCRService.localDetailed(doc.image)
            let text = blocks.map(\.text).joined(separator: "\n")
            if asJSON {
                let encodedBlocks = try JSONEncoder().encode(blocks)
                let jsonBlocks = try JSONSerialization.jsonObject(with: encodedBlocks)
                try printJSON(["provider": "local", "text": text, "blocks": jsonBlocks])
            } else {
                print(text)
            }
            return
        }

        guard let png = doc.png() else {
            throw SnapLiteError(message: "PNG 生成に失敗しました。")
        }
        let apiKey = try resolveAPIKey(args: args, provider: config.provider)
        let text = try await AIClient.recognizeText(png: png, config: config, apiKey: apiKey)
        if asJSON {
            try printJSON(["provider": config.provider.rawValue, "model": config.model, "text": text])
        } else {
            print(text)
        }
    }

    // MARK: - brief

    private static func runBrief(args: [String]) async throws {
        let valueFlags: Set<String> = ["--note", "--spec", "--out", "--provider", "--endpoint", "--model", "--api-key-env"]
        guard let imagePath = positionalArgs(in: args, valueFlags: valueFlags).first else {
            throw SnapLiteError(message: "brief には画像ファイルパスの指定が必要です。")
        }
        let note = try optionValue("--note", in: args) ?? ""
        let doc = try loadDocument(from: imagePath)
        if let specPath = try optionValue("--spec", in: args) {
            let data = try Data(contentsOf: URL(fileURLWithPath: specPath))
            let spec = try JSONDecoder().decode(AnnotationSpec.self, from: data)
            try spec.apply(to: doc)
        }

        let ocrText: String? = args.contains("--with-ocr") ? try OCRService.local(doc.image) : nil
        let markdown: String
        if args.contains("--ai") {
            let config = try resolveAIConfig(args: args, defaultToLocal: false)
            guard let png = doc.png() else {
                throw SnapLiteError(message: "PNG 生成に失敗しました。")
            }
            let apiKey = try resolveAPIKey(args: args, provider: config.provider)
            markdown = try await AIClient.generateInstructionBrief(
                png: png,
                note: note,
                marks: doc.marks,
                ocrText: ocrText,
                config: config,
                apiKey: apiKey
            )
        } else {
            markdown = InstructionBriefFormatter.format(
                imageFilename: URL(fileURLWithPath: imagePath).lastPathComponent,
                imageSize: doc.outputSize,
                note: note,
                marks: doc.marks,
                ocrText: ocrText
            )
        }

        if let outPath = try optionValue("--out", in: args) {
            let outURL = URL(fileURLWithPath: outPath)
            try FileManager.default.createDirectory(
                at: outURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try markdown.write(to: outURL, atomically: true, encoding: .utf8)
        }
        print(markdown, terminator: "")
    }

    // MARK: - capture

    private static func runCapture(args: [String]) throws {
        guard let outPath = try optionValue("--out", in: args) else {
            throw SnapLiteError(message: "capture には --out <output.png> が必要です。")
        }
        let mode = (try optionValue("--mode", in: args) ?? "region").lowercased()
        let scArgs: [String]
        switch mode {
        case "region":
            scArgs = ["-x", "-t", "png", "-i", "-s", outPath]
        case "window":
            scArgs = ["-x", "-t", "png", "-i", "-w", "-o", outPath]
        case "screen":
            scArgs = ["-x", "-t", "png", "-m", outPath]
        default:
            throw SnapLiteError(message: "未対応の --mode です: \(mode) (region | window | screen)")
        }

        let outURL = URL(fileURLWithPath: outPath)
        try FileManager.default.createDirectory(
            at: outURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        process.arguments = scArgs
        try process.run()
        process.waitUntilExit()

        guard process.terminationStatus == 0,
              FileManager.default.fileExists(atPath: outPath),
              let doc = try? loadDocument(from: outPath)
        else {
            throw SnapLiteError(message: "スクリーンショットを取得できませんでした（キャンセルまたは画面収録権限未許可）。")
        }

        try printJSON([
            "output": outPath,
            "width": doc.image.width,
            "height": doc.image.height,
            "mode": mode,
        ])
    }

    // MARK: - Helpers

    private static func loadDocument(from path: String) throws -> CaptureDocument {
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw SnapLiteError(message: "画像ファイルが見つかりません: \(path)")
        }
        guard let image = NSImage(contentsOf: url)?
            .cgImage(forProposedRect: nil, context: nil, hints: nil)
        else {
            throw SnapLiteError(message: "画像を読み込めませんでした: \(path)")
        }
        return CaptureDocument(image: image)
    }

    private static func resolveAIConfig(args: [String], defaultToLocal: Bool) throws -> AIConfiguration {
        let settings = AISettings()
        let provider: AIProviderKind
        if let rawProvider = try optionValue("--provider", in: args)?.lowercased() {
            switch rawProvider {
            case "local", "localonly":
                provider = .localOnly
            case "ollama":
                provider = .ollama
            case "openai", "openai-compatible", "lmstudio":
                provider = .openaiCompatible
            case "claude", "anthropic":
                provider = .anthropic
            case "gemini":
                provider = .gemini
            default:
                throw SnapLiteError(message: "未対応の --provider です: \(rawProvider)")
            }
        } else {
            provider = defaultToLocal ? .localOnly : settings.provider
        }

        let endpoint = try optionValue("--endpoint", in: args)
            ?? (provider == settings.provider ? settings.endpointURL : provider.defaultEndpointURL)
        let model = try optionValue("--model", in: args)
            ?? (provider == settings.provider && !settings.model.isEmpty ? settings.model : provider.defaultModel)
        return AIConfiguration(provider: provider, endpointURL: endpoint, model: model)
    }

    private static func resolveAPIKey(args: [String], provider: AIProviderKind) throws -> String {
        if let envName = try optionValue("--api-key-env", in: args) {
            return ProcessInfo.processInfo.environment[envName] ?? ""
        }
        if let key = try KeychainSecretStore.forProvider(provider).read(), !key.isEmpty {
            return key
        }
        let defaultEnv: String? = switch provider {
        case .anthropic: "ANTHROPIC_API_KEY"
        case .openaiCompatible: "OPENAI_API_KEY"
        case .gemini: "GEMINI_API_KEY"
        case .ollama, .localOnly: nil
        }
        if let defaultEnv, let envValue = ProcessInfo.processInfo.environment[defaultEnv] {
            return envValue
        }
        return ""
    }

    private static func optionValue(_ flag: String, in args: [String]) throws -> String? {
        guard let idx = args.firstIndex(of: flag) else {
            return nil
        }
        return try nextValue(after: idx, in: args, flag: flag)
    }

    private static func nextValue(after index: Int, in args: [String], flag: String) throws -> String {
        let next = index + 1
        guard args.count > next else {
            throw SnapLiteError(message: "\(flag) に値が必要です")
        }
        return args[next]
    }

    private static func positionalArgs(in args: [String], valueFlags: Set<String>) -> [String] {
        var result: [String] = []
        var i = 0
        while i < args.count {
            let token = args[i]
            if valueFlags.contains(token) {
                i += 2
            } else if token.hasPrefix("--") {
                i += 1
            } else {
                result.append(token)
                i += 1
            }
        }
        return result
    }

    private static func parseDouble(_ raw: String, label: String) throws -> Double {
        guard let value = Double(raw.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw SnapLiteError(message: "\(label) の数値が不正です: \(raw)")
        }
        return value
    }

    private static func printJSON(_ object: Any) throws {
        let data = try JSONSerialization.data(
            withJSONObject: object,
            options: [.prettyPrinted, .sortedKeys]
        )
        if let string = String(data: data, encoding: .utf8) {
            print(string)
        }
    }
}
