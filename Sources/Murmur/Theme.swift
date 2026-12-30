import SwiftUI
import MurmurCore

/// The app's colors, for light and dark.
extension Color {
    static let accent = adaptive(light: 0xE8482B, dark: 0xFF6B4A)
    static let canvas = adaptive(light: 0xFFFFFF, dark: 0x101114)
    static let sidebar = adaptive(light: 0xF4F5F7, dark: 0x17181C)
    static let raised = adaptive(light: 0xECEEF1, dark: 0x212329)
    static let hairline = adaptive(light: 0x000000, dark: 0xFFFFFF, opacity: 0.08)
    static let ink = adaptive(light: 0x15171C, dark: 0xF2F3F5)
    static let inkSoft = adaptive(light: 0x5F6673, dark: 0x9BA1AD)
    static let inkFaint = adaptive(light: 0x8D94A1, dark: 0x6D7380)

    private static func adaptive(light: UInt32, dark: UInt32, opacity: CGFloat = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: opacity)
        })
    }
}

extension Font {
    /// For transcripts: Vazirmatn where the system font has no good letters.
    static func transcript(_ language: String?, _ size: CGFloat) -> Font {
        LanguageCatalog.isRightToLeft(language ?? "") ? .custom("Vazirmatn", size: size).weight(.medium) : .system(size: size, weight: .medium)
    }

    static func time(_ size: CGFloat) -> Font { .system(size: size, weight: .medium).monospacedDigit() }
}

/// 1:05:09 or 5:09
func clock(_ seconds: Double) -> String {
    let total = Int(max(seconds, 0))
    return total >= 3600
        ? String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
        : String(format: "%d:%02d", total / 60, total % 60)
}

func files(_ number: Int) -> String { number == 1 ? "1 file" : "\(number) files" }

extension View {
    /// A transcript reads in its own language's direction.
    func direction(of language: String?) -> some View {
        environment(\.layoutDirection, LanguageCatalog.isRightToLeft(language ?? "") ? .rightToLeft : .leftToRight)
    }
}

/// The one important action on a screen.
struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(height: 34)
            .background(Color(nsColor: NSColor(srgbRed: 0.89, green: 0.27, blue: 0.15, alpha: 1)), in: .capsule)
            .brightness(configuration.isPressed ? -0.08 : 0)
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(.capsule)
    }
}

struct SoftButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 14)
            .frame(height: 34)
            .background(Color.raised, in: .capsule)
            .brightness(configuration.isPressed ? -0.06 : isHovered ? 0.04 : 0)
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(.capsule)
            .onHover { isHovered = $0 }
    }
}

/// A round button that is only a symbol.
struct IconButton: ButtonStyle {
    var size: CGFloat = 32
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: size * 0.44, weight: .medium))
            .foregroundStyle(isHovered && isEnabled ? Color.ink : Color.inkSoft)
            .frame(width: size, height: size)
            .background(isHovered && isEnabled ? Color.raised : .clear, in: .circle)
            .opacity(isEnabled ? (configuration.isPressed ? 0.6 : 1) : 0.35)
            .contentShape(.circle)
            .onHover { isHovered = $0 }
    }
}

/// Bars of loudness. The played part is colored.
struct WaveformView: View {
    let levels: [Float]
    /// How much of the width the levels cover, for a file that is still being heard.
    var extent = 1.0
    var played = 0.0
    var barWidth: CGFloat = 3
    var color = Color.accent

    var body: some View {
        Canvas { context, size in
            let step = barWidth * 1.75
            let count = max(Int(size.width / step), 1)
            // How many levels one bar stands for.
            let share = Double(levels.count) / (Double(count) * extent)
            for index in 0..<count {
                let place = (Double(index) + 0.5) / Double(count)
                let isHeard = place <= extent
                var height = barWidth
                if isHeard, !levels.isEmpty {
                    let from = min(Int(Double(index) * share), levels.count - 1)
                    let to = min(max(Int(Double(index + 1) * share), from + 1), levels.count)
                    height = max(barWidth, CGFloat(levels[from..<to].reduce(0, +) / Float(to - from)) * size.height)
                }
                let x = CGFloat(place) * size.width - barWidth / 2
                let bar = CGRect(x: x, y: (size.height - height) / 2, width: barWidth, height: height)
                let shade = place <= played ? color : Color.inkFaint.opacity(isHeard ? 0.55 : 0.2)
                context.fill(Path(roundedRect: bar, cornerRadius: barWidth / 2), with: .color(shade))
            }
        }
    }
}
