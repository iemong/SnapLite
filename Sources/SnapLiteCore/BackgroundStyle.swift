import CoreGraphics
import Foundation

public struct BackgroundStyle: Equatable, Sendable {
    public struct RGBAColor: Equatable, Sendable {
        public let red: CGFloat
        public let green: CGFloat
        public let blue: CGFloat
        public let alpha: CGFloat

        public init(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat = 1) {
            self.red = red
            self.green = green
            self.blue = blue
            self.alpha = alpha
        }

        public var cgColor: CGColor {
            CGColor(
                colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                components: [red, green, blue, alpha]
            )!
        }
    }

    public enum Preset: String, CaseIterable, Sendable {
        case none
        case sunset
        case ocean
        case lavender
        case mint
        case midnight

        public var title: String {
            switch self {
            case .none:
                return "なし"
            case .sunset:
                return "Sunset"
            case .ocean:
                return "Ocean"
            case .lavender:
                return "Lavender"
            case .mint:
                return "Mint"
            case .midnight:
                return "Midnight"
            }
        }

        public var gradientColors: [RGBAColor] {
            switch self {
            case .none:
                return []
            case .sunset:
                return [
                    RGBAColor(red: 1.0, green: 0.42, blue: 0.42),
                    RGBAColor(red: 1.0, green: 0.64, blue: 0.30),
                    RGBAColor(red: 1.0, green: 0.37, blue: 0.61),
                ]
            case .ocean:
                return [
                    RGBAColor(red: 0.0, green: 0.78, blue: 0.98),
                    RGBAColor(red: 0.0, green: 0.36, blue: 0.92),
                ]
            case .lavender:
                return [
                    RGBAColor(red: 0.56, green: 0.33, blue: 0.91),
                    RGBAColor(red: 0.28, green: 0.46, blue: 0.90),
                ]
            case .mint:
                return [
                    RGBAColor(red: 0.07, green: 0.60, blue: 0.56),
                    RGBAColor(red: 0.22, green: 0.94, blue: 0.49),
                ]
            case .midnight:
                return [
                    RGBAColor(red: 0.14, green: 0.15, blue: 0.15),
                    RGBAColor(red: 0.25, green: 0.26, blue: 0.27),
                ]
            }
        }
    }

    public enum PaddingPreset: CGFloat, CaseIterable, Sendable {
        case small = 32
        case medium = 64
        case large = 96

        public var title: String {
            switch self {
            case .small:
                return "小"
            case .medium:
                return "中"
            case .large:
                return "大"
            }
        }
    }

    public static let none = BackgroundStyle(preset: .none)

    public var preset: Preset
    public var padding: CGFloat
    public var cornerRadius: CGFloat
    public var shadowEnabled: Bool

    public init(
        preset: Preset = .none,
        padding: CGFloat = 64,
        cornerRadius: CGFloat = 16,
        shadowEnabled: Bool = true
    ) {
        self.preset = preset
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.shadowEnabled = shadowEnabled
    }

    public var isEnabled: Bool {
        preset != .none
    }
}
