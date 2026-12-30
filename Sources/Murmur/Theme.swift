import SwiftUI
import MurmurCore

/// The app's colors: a page under a sunrise, or under a sunset.
extension Color {
    static let ink = adaptive(light: 0x1A2238, dark: 0xF5E9DC)
    static let inkSoft = adaptive(light: 0x4F5872, dark: 0xC0AFB9)
    static let inkFaint = adaptive(light: 0x6A7289, dark: 0x9C8A99)
    static let page = adaptive(light: 0xF3F5F7, dark: 0x150F1A)
    static let raised = adaptive(light: 0xE4E8EE, dark: 0x2A1F31)
    static let hairline = adaptive(light: 0xCBD1DB, dark: 0x3B2D42)
    static let accent = adaptive(light: 0x6D3D63, dark: 0xF0A566)
    static let alarm = adaptive(light: 0x9E3630, dark: 0xFF9C80)
    /// The pen that marks the spoken word, and what is written under it.
    static let marker = adaptive(light: 0xF3E14C, dark: 0xF6B65C)
    /// The microphone is on.
    static let live = Color(.sRGB, red: 0.91, green: 0.3, blue: 0.24)
    static let marked = Color(.sRGB, red: 0.102, green: 0.133, blue: 0.22)

    fileprivate static let sky: [(Color, Double)] = [
        (adaptive(light: 0x8B9AB8, dark: 0x15152F), 0), (adaptive(light: 0xB3B9CC, dark: 0x352453), 0.36),
        (adaptive(light: 0xD9D3D6, dark: 0x74305C), 0.62), (adaptive(light: 0xEBDDC6, dark: 0xB4484A), 0.79),
        (adaptive(light: 0xEFE6BF, dark: 0xD8743C), 0.89), (page, 1),
    ]
    fileprivate static let sun = adaptive(light: 0xFFF8DC, dark: 0xFFC772)

    private static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let hex = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
}

/// Fades into the page at its lower edge, where the sun is.
struct SkyView: View {
    var sunFollowsPlayer = false
    var hasSun = true

    var body: some View {
        LinearGradient(stops: Color.sky.map { .init(color: $0.0, location: $0.1) }, startPoint: .top, endPoint: .bottom)
            .overlay { if sunFollowsPlayer { TravelingSun() } else if hasSun { Sun(place: 0.74) } }
            .clipped()
            .accessibilityHidden(true)
    }
}

/// Crosses the horizon while a recording plays.
private struct TravelingSun: View {
    @Environment(Player.self) private var player

    var body: some View { Sun(place: 0.09 + 0.875 * player.progress) }
}

private struct Sun: View {
    /// Across the sky, from 0 to 1.
    let place: Double

    var body: some View {
        GeometryReader { sky in
            let horizon = sky.size.height * 0.9, x = place * sky.size.width
            ZStack {
                RadialGradient(colors: [.sun.opacity(0.6), .sun.opacity(0.18), .sun.opacity(0)], center: .center, startRadius: 0, endRadius: 210)
                    .frame(width: 620, height: 420)
                    .scaleEffect(y: 0.62)
                Circle().fill(Color.sun).frame(width: 54, height: 54).opacity(0.9)
                    .mask(alignment: .top) { Rectangle().frame(height: 30) }
            }
            .position(x: x, y: horizon)
            .mask { LinearGradient(stops: [.init(color: .black, location: 0.9), .init(color: .clear, location: 0.985)], startPoint: .top, endPoint: .bottom) }
        }
    }
}

extension Font {
    static func ui(_ size: CGFloat, bold: Bool = false) -> Font { face(bold ? "Optima-Bold" : "Optima-Regular", size, bold: bold) }

    static func transcript(_ language: String?, _ size: CGFloat) -> Font {
        LanguageCatalog.isRightToLeft(language ?? "") ? .custom("Vazirmatn", fixedSize: size) : face("Charter-Roman", size)
    }

    /// A Latin face that takes its Persian and Arabic letters from Vazirmatn.
    private static func face(_ name: String, _ size: CGFloat, bold: Bool = false) -> Font {
        let persian = NSFontDescriptor(fontAttributes: [.family: "Vazirmatn", .face: bold ? "Bold" : "Regular"])
        let descriptor = NSFontDescriptor(name: name, size: size).addingAttributes([.cascadeList: [persian]])
        return Font(NSFont(descriptor: descriptor, size: size) ?? .systemFont(ofSize: size))
    }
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

// MARK: - Controls

/// The one important action on a screen.
struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.ui(15))
            .foregroundStyle(Color.page)
            .padding(.horizontal, 15)
            .frame(height: 32)
            .background(Color.ink.opacity(configuration.isPressed ? 0.8 : 1), in: .rect(cornerRadius: 3))
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(.rect)
    }
}

struct SoftButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.ui(15))
            .foregroundStyle(Color.ink)
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(Color.ink.opacity(configuration.isPressed ? 0.14 : isHovered ? 0.07 : 0), in: .rect(cornerRadius: 3))
            .overlay { RoundedRectangle(cornerRadius: 3).strokeBorder(Color.ink.opacity(0.45)) }
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(.rect)
            .onHover { isHovered = $0 }
    }
}

extension View {
    /// An action written as a word. It can be clicked well outside of its letters, though it takes little more space than they do.
    func wordButton(_ size: CGFloat = 15) -> some View {
        // The space is given back out here, because a button ignores clicks outside of its own frame.
        buttonStyle(WordButton(size: size)).padding(.horizontal, -9).padding(.vertical, -3)
    }
}

private struct WordButton: ButtonStyle {
    let size: CGFloat
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.ui(size))
            .foregroundStyle(Color.ink)
            .opacity(isEnabled ? 1 : 0.4)
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .background(Color.ink.opacity(!isEnabled ? 0 : configuration.isPressed ? 0.16 : isHovered ? 0.08 : 0), in: .rect(cornerRadius: 3))
            .contentShape(.rect)
            .onHover { isHovered = $0 }
    }
}

/// A symbol in a square that is large enough to hit without aiming.
struct IconButton: ButtonStyle {
    var symbol: CGFloat = 14
    var side: CGFloat = 34
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(.system(size: symbol, weight: .medium))
            .frame(width: side, height: side)
            .background(Color.ink.opacity(!isEnabled ? 0 : configuration.isPressed ? 0.18 : isHovered ? 0.1 : 0), in: .rect(cornerRadius: 4))
            .opacity(isEnabled ? 1 : 0.35)
            .contentShape(.rect)
            .onHover { isHovered = $0 }
    }
}

struct Bar: View {
    let value: Double

    var body: some View {
        GeometryReader { area in
            Rectangle().fill(Color.hairline)
            Rectangle().fill(Color.ink).frame(width: max(2, area.size.width * min(value, 1)))
                .animation(.smooth, value: value)
        }
        .frame(height: 2)
        .accessibilityElement()
        .accessibilityValue("\(Int(value * 100)) percent")
    }
}

/// Text to search for, written on a line.
struct SearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        HStack(spacing: 6) {
            TextField(prompt, text: $text).textFieldStyle(.plain).font(.ui(15))
            if !text.isEmpty {
                Button("Clear") { text = "" }.buttonStyle(WordButton(size: 13))
            }
        }
        .frame(height: 26)
        .overlay(alignment: .bottom) { Rectangle().fill(Color.ink.opacity(0.4)).frame(height: 1) }
    }
}
