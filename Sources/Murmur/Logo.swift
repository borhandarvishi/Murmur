import SwiftUI

/// A comma, which is also a starling in flight. It is about 2 wide and 4 high, with its head around the origin.
enum Comma {
    static let path = Path { path in
        path.move(to: CGPoint(x: 0, y: -1))
        path.addCurve(to: CGPoint(x: 1.05, y: 0.2), control1: CGPoint(x: 0.75, y: -1), control2: CGPoint(x: 1.12, y: -0.45))
        path.addCurve(to: CGPoint(x: -1, y: 2.75), control1: CGPoint(x: 0.98, y: 1.3), control2: CGPoint(x: 0.2, y: 2.25))
        path.addCurve(to: CGPoint(x: 0.05, y: 0.95), control1: CGPoint(x: -0.35, y: 2), control2: CGPoint(x: 0.05, y: 1.45))
        path.addCurve(to: CGPoint(x: -1, y: 0), control1: CGPoint(x: -0.6, y: 1), control2: CGPoint(x: -1, y: 0.55))
        path.addCurve(to: CGPoint(x: 0, y: -1), control1: CGPoint(x: -1, y: -0.6), control2: CGPoint(x: -0.55, y: -1))
        path.closeSubpath()
    }

    static func placed(x: Double, y: Double, size: Double, angle: Double) -> CGAffineTransform {
        CGAffineTransform(translationX: x, y: y).rotated(by: angle).scaledBy(x: size, y: size)
    }
}

/// The same numbers every time, so that a flock always looks the same.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64

    init(_ seed: Int) { state = UInt64(truncatingIfNeeded: seed) &* 0x9E37_79B9_7F4A_7C15 }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// The mark: a murmuration of commas that together make one comma.
enum Mark {
    struct Bird { var x, y, size, angle: Double }

    /// In the measure of `Comma.path`.
    static let birds: [Bird] = {
        let comma = Comma.path.cgPath
        var random = SeededRandom(42), birds: [Bird] = [], strays = 0
        for _ in 0..<60_000 {
            let x = Double.random(in: -1.35...1.35, using: &random), y = Double.random(in: -1.3...3, using: &random)
            let isInside = comma.contains(CGPoint(x: x, y: y))
            if !isInside {
                let isNear = comma.contains(CGPoint(x: x * 0.8, y: y < 0.9 ? y * 0.8 : y * 0.93))
                guard isNear, strays < 14, Double.random(in: 0...1, using: &random) < 0.05 else { continue }
            }
            let isDeep = comma.contains(CGPoint(x: x * 1.25, y: y < 0.9 ? y * 1.25 : y))
            let size = (isInside ? isDeep ? 0.082 : 0.052 : 0.035) * Double.random(in: 0.8...1.25, using: &random) * (y > 1.3 ? 0.78 : 1)
            guard !birds.contains(where: { hypot($0.x - x, $0.y - y) < ($0.size + size) * 1.16 }) else { continue }
            if !isInside { strays += 1 }
            birds.append(Bird(x: x, y: y, size: size, angle: atan2(y - 0.1, x) * 0.55 + y * 0.32 + 0.2))
        }
        return birds
    }()
}

/// Draws the mark. `gathered` goes from 0, birds all over the sky, to 1.
struct MarkView: View, Animatable {
    var gathered = 1.0
    var color = Color.primary

    var animatableData: Double {
        get { gathered }
        set { gathered = newValue }
    }

    var body: some View {
        Canvas { context, size in
            let unit = size.height / 4.3
            var path = Path()
            for (index, bird) in Mark.birds.enumerated() {
                // Each one starts a little later than the one before.
                let own = min(max(gathered * 1.6 - Double(index % 97) / 97 * 0.6, 0), 1)
                let away = pow(1 - own, 3)
                let x = bird.x + away * cos(Double(index) * 2.4) * 2.6, y = bird.y - away * (0.6 + sin(Double(index) * 1.3) * 1.2)
                path.addPath(Comma.path, transform: Comma.placed(
                    x: size.width / 2 + x * unit, y: (y + 1.25) * unit, size: bird.size * unit * (1 - away * 0.4), angle: bird.angle + away))
            }
            context.fill(path, with: .color(color.opacity(min(gathered * 3, 1))))
        }
        .accessibilityHidden(true)
    }
}

/// One comma, for small places.
struct CommaView: View {
    var height: CGFloat

    var body: some View {
        Canvas { context, size in
            context.fill(Comma.path.applying(Comma.placed(x: size.width / 2, y: height * 0.27, size: height / 3.8, angle: 0)), with: .foreground)
        }
        .frame(width: height * 0.62, height: height)
        .accessibilityHidden(true)
    }
}

/// The app icon: the mark in an evening sky. Small icons show a single comma.
struct IconView: View {
    var isSmall = false

    var body: some View {
        let ink = Color(.sRGB, red: 0.102, green: 0.133, blue: 0.22)
        ZStack {
            RoundedRectangle(cornerRadius: 186, style: .continuous)
                .fill(LinearGradient(stops: [
                    .init(color: Color(.sRGB, red: 0.498, green: 0.561, blue: 0.69), location: 0),
                    .init(color: Color(.sRGB, red: 0.702, green: 0.725, blue: 0.8), location: 0.42),
                    .init(color: Color(.sRGB, red: 0.863, green: 0.835, blue: 0.839), location: 0.7),
                    .init(color: Color(.sRGB, red: 0.945, green: 0.902, blue: 0.675), location: 1),
                ], startPoint: .top, endPoint: .bottom))
                .shadow(color: .black.opacity(0.28), radius: 14, y: 10)
            if isSmall {
                CommaView(height: 600).foregroundStyle(ink)
            } else {
                MarkView(color: ink).frame(width: 560, height: 660)
            }
        }
        .frame(width: 824, height: 824)
        .frame(width: 1024, height: 1024)
    }
}
