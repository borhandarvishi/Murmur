import SwiftUI

/// The mark: three waves of sound that calm down into three lines of text.
struct Logo: Shape {
    static let strokeWidth: CGFloat = 0.078  // of the width

    func path(in rect: CGRect) -> Path {
        var path = Path()
        for (line, length) in [0.96, 1.0, 0.7].enumerated() {
            let middle = 0.21 + Double(line) * 0.29
            for step in 0...120 {
                let x = 0.05 + (length - 0.1) * Double(step) / 120
                let calm = min(max((x - 0.2) / 0.42, 0), 1)
                let height = 0.082 * (1 - calm * calm * (3 - 2 * calm))
                let y = middle - height * sin((x - 0.05) * 2 * .pi * 4)
                let point = CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
                if step == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
        }
        return path
    }
}

/// Sound is warm, text is plain.
struct LogoView: View {
    var size: CGFloat
    var ink = Color.primary

    var body: some View {
        Logo()
            .stroke(LinearGradient(stops: [.init(color: Self.warm, location: 0.1), .init(color: Self.glow, location: 0.42),
                                           .init(color: ink, location: 0.72)], startPoint: .leading, endPoint: .trailing),
                    style: StrokeStyle(lineWidth: size * Logo.strokeWidth, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    static let warm = Color(.sRGB, red: 1, green: 0.36, blue: 0.22)
    static let glow = Color(.sRGB, red: 1, green: 0.62, blue: 0.38)
}

/// The app icon.
struct IconView: View {
    var body: some View {
        LogoView(size: 540, ink: .white)
            .frame(width: 824, height: 824)
            .background {
                RoundedRectangle(cornerRadius: 186, style: .continuous).fill(LinearGradient(colors: [Color(.sRGB, red: 0.17, green: 0.18, blue: 0.23), Color(.sRGB, red: 0.06, green: 0.065, blue: 0.09)],
                                       startPoint: .top, endPoint: .bottom))
                    .shadow(color: .black.opacity(0.3), radius: 14, y: 10)
            }
            .overlay { RoundedRectangle(cornerRadius: 186, style: .continuous).strokeBorder(.white.opacity(0.1), lineWidth: 3) }
            .frame(width: 1024, height: 1024)
    }
}
