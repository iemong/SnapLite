import AppKit
import Foundation

public struct AnnotationSpec: Codable, Equatable, Sendable {
    public enum CoordinateOrigin: String, Codable, Sendable {
        case topLeft = "top-left"
        case bottomLeft = "bottom-left"
    }

    public enum CoordinateUnits: String, Codable, Sendable {
        case pixels
        case normalized
    }

    public struct PointSpec: Codable, Equatable, Sendable {
        public var x: Double
        public var y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    public struct CropSpec: Codable, Equatable, Sendable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    public struct BackgroundSpec: Codable, Equatable, Sendable {
        public var preset: String
        public var padding: Double?
        public var cornerRadius: Double?
        public var shadow: Bool?

        public init(
            preset: String,
            padding: Double? = nil,
            cornerRadius: Double? = nil,
            shadow: Bool? = nil
        ) {
            self.preset = preset
            self.padding = padding
            self.cornerRadius = cornerRadius
            self.shadow = shadow
        }
    }

    public struct Operation: Codable, Equatable, Sendable {
        public var kind: String
        public var x: Double?
        public var y: Double?
        public var width: Double?
        public var height: Double?
        public var from: PointSpec?
        public var to: PointSpec?
        public var text: String?
        public var number: Int?
        public var color: String?
        public var strokeWidth: Double?

        public init(
            kind: String,
            x: Double? = nil,
            y: Double? = nil,
            width: Double? = nil,
            height: Double? = nil,
            from: PointSpec? = nil,
            to: PointSpec? = nil,
            text: String? = nil,
            number: Int? = nil,
            color: String? = nil,
            strokeWidth: Double? = nil
        ) {
            self.kind = kind
            self.x = x
            self.y = y
            self.width = width
            self.height = height
            self.from = from
            self.to = to
            self.text = text
            self.number = number
            self.color = color
            self.strokeWidth = strokeWidth
        }
    }

    public var origin: CoordinateOrigin?
    public var units: CoordinateUnits?
    public var crop: CropSpec?
    public var background: BackgroundSpec?
    public var annotations: [Operation]

    public init(
        origin: CoordinateOrigin? = .topLeft,
        units: CoordinateUnits? = .pixels,
        crop: CropSpec? = nil,
        background: BackgroundSpec? = nil,
        annotations: [Operation] = []
    ) {
        self.origin = origin
        self.units = units
        self.crop = crop
        self.background = background
        self.annotations = annotations
    }

    public func apply(to document: CaptureDocument) throws {
        let imageWidth = Double(document.image.width)
        let imageHeight = Double(document.image.height)
        let resolvedOrigin = origin ?? .topLeft
        let resolvedUnits = units ?? .pixels

        for operation in annotations {
            let mark = try buildMark(
                from: operation,
                imageWidth: imageWidth,
                imageHeight: imageHeight,
                origin: resolvedOrigin,
                units: resolvedUnits
            )
            document.add(mark)
        }

        if let crop {
            let rect = convertRect(
                x: crop.x,
                y: crop.y,
                width: crop.width,
                height: crop.height,
                imageWidth: imageWidth,
                imageHeight: imageHeight,
                origin: resolvedOrigin,
                units: resolvedUnits
            )
            guard rect.width >= 16, rect.height >= 16 else {
                throw SnapLiteError(message: "切り抜きサイズ（width, height）は 16px 以上で指定してください")
            }
            document.setCrop(rect)
        }

        if let background {
            let normalizedName = background.preset.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard let preset = BackgroundStyle.Preset.allCases.first(where: { $0.rawValue.lowercased() == normalizedName }) else {
                let choices = BackgroundStyle.Preset.allCases.map(\.rawValue).joined(separator: ", ")
                throw SnapLiteError(message: "不正な背景プリセットです: \(background.preset)（候補: \(choices)）")
            }
            let style = BackgroundStyle(
                preset: preset,
                padding: background.padding ?? 64,
                cornerRadius: background.cornerRadius ?? 16,
                shadowEnabled: background.shadow ?? true
            )
            document.setBackground(style)
        }
    }

    private func buildMark(
        from op: Operation,
        imageWidth: Double,
        imageHeight: Double,
        origin: CoordinateOrigin,
        units: CoordinateUnits
    ) throws -> Mark {
        let kind = op.kind.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let stroke = CGFloat(op.strokeWidth ?? 5)
        let defaultColorName = kind == "highlight" ? "yellow" : "red"
        let color = try Self.parseColor(op.color ?? defaultColorName)

        switch kind {
        case "arrow":
            let fromSpec = try requireArrowStart(op)
            let toSpec = try requireArrowEnd(op)
            let start = convertPoint(x: fromSpec.x, y: fromSpec.y, imageWidth: imageWidth, imageHeight: imageHeight, origin: origin, units: units)
            let end = convertPoint(x: toSpec.x, y: toSpec.y, imageWidth: imageWidth, imageHeight: imageHeight, origin: origin, units: units)
            return Mark(tool: .arrow, start: start, end: end, color: color, strokeWidth: stroke)

        case "rect", "rectangle", "highlight", "pixelate":
            guard let x = op.x, let y = op.y, let w = op.width, let h = op.height else {
                throw SnapLiteError(message: "\(op.kind) には x, y, width, height の指定が必要です")
            }
            guard w > 0, h > 0 else {
                throw SnapLiteError(message: "\(op.kind) の width, height は正の値にしてください")
            }
            let rect = convertRect(x: x, y: y, width: w, height: h, imageWidth: imageWidth, imageHeight: imageHeight, origin: origin, units: units)
            let tool: Tool = switch kind {
            case "highlight": .highlight
            case "pixelate": .pixelate
            default: .rectangle
            }
            return Mark(
                tool: tool,
                start: CGPoint(x: rect.minX, y: rect.minY),
                end: CGPoint(x: rect.maxX, y: rect.maxY),
                color: color,
                strokeWidth: stroke
            )

        case "counter":
            let px = op.x ?? op.from?.x
            let py = op.y ?? op.from?.y
            guard let px, let py else {
                throw SnapLiteError(message: "counter には x, y（または from）の指定が必要です")
            }
            let point = convertPoint(x: px, y: py, imageWidth: imageWidth, imageHeight: imageHeight, origin: origin, units: units)
            return Mark(tool: .counter, start: point, end: point, number: op.number, color: color, strokeWidth: stroke)

        case "text":
            let px = op.x ?? op.from?.x
            let py = op.y ?? op.from?.y
            guard let px, let py else {
                throw SnapLiteError(message: "text には x, y の指定が必要です")
            }
            let content = (op.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !content.isEmpty else {
                throw SnapLiteError(message: "text には空でない text 文字列が必要です")
            }
            let point = convertTextPoint(x: px, y: py, imageWidth: imageWidth, imageHeight: imageHeight, origin: origin, units: units)
            return Mark(tool: .text, start: point, end: point, text: content, color: color, strokeWidth: stroke)

        default:
            throw SnapLiteError(message: "未対応の注釈種別です: \(op.kind)")
        }
    }

    private func requireArrowStart(_ op: Operation) throws -> PointSpec {
        if let from = op.from {
            return from
        }
        if let x = op.x, let y = op.y {
            return PointSpec(x: x, y: y)
        }
        throw SnapLiteError(message: "arrow には from（または x, y）の指定が必要です")
    }

    private func requireArrowEnd(_ op: Operation) throws -> PointSpec {
        if let to = op.to {
            return to
        }
        if let x = op.x, let y = op.y, let w = op.width, let h = op.height {
            return PointSpec(x: x + w, y: y + h)
        }
        throw SnapLiteError(message: "arrow には to（または width, height）の指定が必要です")
    }

    private func scaleCoordinates(
        x: Double,
        y: Double,
        imageWidth: Double,
        imageHeight: Double,
        units: CoordinateUnits
    ) -> (Double, Double) {
        switch units {
        case .pixels:
            return (x, y)
        case .normalized:
            return (x * imageWidth, y * imageHeight)
        }
    }

    private func convertPoint(
        x: Double,
        y: Double,
        imageWidth: Double,
        imageHeight: Double,
        origin: CoordinateOrigin,
        units: CoordinateUnits
    ) -> CGPoint {
        let (px, py) = scaleCoordinates(x: x, y: y, imageWidth: imageWidth, imageHeight: imageHeight, units: units)
        switch origin {
        case .topLeft:
            return CGPoint(x: px, y: imageHeight - py)
        case .bottomLeft:
            return CGPoint(x: px, y: py)
        }
    }

    private func convertTextPoint(
        x: Double,
        y: Double,
        imageWidth: Double,
        imageHeight: Double,
        origin: CoordinateOrigin,
        units: CoordinateUnits
    ) -> CGPoint {
        let (px, py) = scaleCoordinates(x: x, y: y, imageWidth: imageWidth, imageHeight: imageHeight, units: units)
        switch origin {
        case .topLeft:
            return CGPoint(x: px, y: max(0, imageHeight - py - 34))
        case .bottomLeft:
            return CGPoint(x: px, y: py)
        }
    }

    private func convertRect(
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        imageWidth: Double,
        imageHeight: Double,
        origin: CoordinateOrigin,
        units: CoordinateUnits
    ) -> CGRect {
        let (px, py) = scaleCoordinates(x: x, y: y, imageWidth: imageWidth, imageHeight: imageHeight, units: units)
        let (pw, ph) = scaleCoordinates(x: width, y: height, imageWidth: imageWidth, imageHeight: imageHeight, units: units)
        switch origin {
        case .topLeft:
            return CGRect(x: px, y: imageHeight - py - ph, width: pw, height: ph)
        case .bottomLeft:
            return CGRect(x: px, y: py, width: pw, height: ph)
        }
    }

    public static func parseColor(_ raw: String?) throws -> NSColor {
        guard let raw else {
            return ColorPalette.swatches[0].color
        }
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch cleaned {
        case "red", "赤":
            return ColorPalette.swatches[0].color
        case "orange", "オレンジ":
            return ColorPalette.swatches[1].color
        case "yellow", "黄":
            return ColorPalette.swatches[2].color
        case "green", "緑":
            return ColorPalette.swatches[3].color
        case "blue", "青":
            return ColorPalette.swatches[4].color
        case "black", "黒":
            return ColorPalette.swatches[5].color
        case "white", "白":
            return .white
        default:
            let hex = cleaned.hasPrefix("#") ? String(cleaned.dropFirst()) : cleaned
            guard hex.count == 6, let value = UInt64(hex, radix: 16) else {
                throw SnapLiteError(message: "不正な色指定です: \(raw)（red/orange/yellow/green/blue/black/white または #RRGGBB）")
            }
            let r = CGFloat((value >> 16) & 0xFF) / 255.0
            let g = CGFloat((value >> 8) & 0xFF) / 255.0
            let b = CGFloat(value & 0xFF) / 255.0
            return NSColor(calibratedRed: r, green: g, blue: b, alpha: 1.0)
        }
    }

    public static func jsonSchema() -> String {
        """
        {
          "$schema": "https://json-schema.org/draft/2020-12/schema",
          "title": "SnapLiteAnnotationSpec",
          "type": "object",
          "properties": {
            "origin": {
              "type": "string",
              "enum": ["top-left", "bottom-left"],
              "default": "top-left"
            },
            "units": {
              "type": "string",
              "enum": ["pixels", "normalized"],
              "default": "pixels"
            },
            "crop": {
              "type": "object",
              "required": ["x", "y", "width", "height"],
              "properties": {
                "x": { "type": "number" },
                "y": { "type": "number" },
                "width": { "type": "number", "minimum": 16 },
                "height": { "type": "number", "minimum": 16 }
              }
            },
            "background": {
              "type": "object",
              "required": ["preset"],
              "properties": {
                "preset": {
                  "type": "string",
                  "enum": ["none", "sunset", "ocean", "lavender", "mint", "midnight"]
                },
                "padding": { "type": "number" },
                "cornerRadius": { "type": "number" },
                "shadow": { "type": "boolean" }
              }
            },
            "annotations": {
              "type": "array",
              "items": {
                "type": "object",
                "required": ["kind"],
                "properties": {
                  "kind": {
                    "type": "string",
                    "enum": ["arrow", "rect", "rectangle", "highlight", "counter", "text", "pixelate"]
                  },
                  "x": { "type": "number" },
                  "y": { "type": "number" },
                  "width": { "type": "number" },
                  "height": { "type": "number" },
                  "from": {
                    "type": "object",
                    "required": ["x", "y"],
                    "properties": { "x": { "type": "number" }, "y": { "type": "number" } }
                  },
                  "to": {
                    "type": "object",
                    "required": ["x", "y"],
                    "properties": { "x": { "type": "number" }, "y": { "type": "number" } }
                  },
                  "text": { "type": "string" },
                  "number": { "type": "integer" },
                  "color": { "type": "string" },
                  "strokeWidth": { "type": "number" }
                }
              }
            }
          },
          "required": ["annotations"]
        }
        """
    }

    public static func anthropicToolDefinitions() -> String {
        """
        [
          {
            "name": "snaplite_inspect",
            "description": "Inspect a screenshot PNG/JPEG to read its pixel dimensions and OCR text blocks with top-left coordinates before drawing annotations. Execute via: snaplite inspect <image> --ocr",
            "input_schema": {
              "type": "object",
              "properties": {
                "image_path": { "type": "string", "description": "Path to input screenshot image" },
                "ocr": { "type": "boolean", "description": "Whether to run local Apple Vision OCR with bounding boxes", "default": true }
              },
              "required": ["image_path"]
            }
          },
          {
            "name": "snaplite_annotate",
            "description": "Draw structured annotations (rectangles, arrows, highlights, numbered callouts, text labels, pixelate redactions, crop, and gradient background) onto a screenshot image without freehand drawing. Execute via: snaplite annotate <input> --out <output> --stdin",
            "input_schema": {
              "type": "object",
              "properties": {
                "input_path": { "type": "string" },
                "output_path": { "type": "string" },
                "spec": {
                  "type": "object",
                  "properties": {
                    "origin": { "type": "string", "enum": ["top-left", "bottom-left"], "default": "top-left" },
                    "units": { "type": "string", "enum": ["pixels", "normalized"], "default": "pixels" },
                    "crop": {
                      "type": "object",
                      "properties": {
                        "x": { "type": "number" },
                        "y": { "type": "number" },
                        "width": { "type": "number" },
                        "height": { "type": "number" }
                      },
                      "required": ["x", "y", "width", "height"]
                    },
                    "background": {
                      "type": "object",
                      "properties": {
                        "preset": { "type": "string", "enum": ["none", "sunset", "ocean", "lavender", "mint", "midnight"] },
                        "padding": { "type": "number" },
                        "cornerRadius": { "type": "number" },
                        "shadow": { "type": "boolean" }
                      },
                      "required": ["preset"]
                    },
                    "annotations": {
                      "type": "array",
                      "items": {
                        "type": "object",
                        "properties": {
                          "kind": { "type": "string", "enum": ["arrow", "rect", "highlight", "counter", "text", "pixelate"] },
                          "x": { "type": "number" },
                          "y": { "type": "number" },
                          "width": { "type": "number" },
                          "height": { "type": "number" },
                          "from": { "type": "object", "properties": { "x": { "type": "number" }, "y": { "type": "number" } }, "required": ["x", "y"] },
                          "to": { "type": "object", "properties": { "x": { "type": "number" }, "y": { "type": "number" } }, "required": ["x", "y"] },
                          "text": { "type": "string" },
                          "number": { "type": "integer" },
                          "color": { "type": "string" },
                          "strokeWidth": { "type": "number" }
                        },
                        "required": ["kind"]
                      }
                    }
                  },
                  "required": ["annotations"]
                }
              },
              "required": ["input_path", "output_path", "spec"]
            }
          },
          {
            "name": "snaplite_brief",
            "description": "Generate a Markdown instruction brief combining screenshot metadata, annotation summary, optional OCR, and user voice/text note. Execute via: snaplite brief <image> --note <text> --out <output.md>",
            "input_schema": {
              "type": "object",
              "properties": {
                "image_path": { "type": "string" },
                "note": { "type": "string" },
                "spec_path": { "type": "string" },
                "output_path": { "type": "string" },
                "with_ocr": { "type": "boolean", "default": false }
              },
              "required": ["image_path", "note"]
            }
          }
        ]
        """
    }
}
