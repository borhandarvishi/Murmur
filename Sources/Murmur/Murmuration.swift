import SwiftUI
import MurmurCore

/// A flock that stays together in the sky and flies to the sound: wider when it is loud, and with every beat
/// a wave runs through it from bird to bird, as in a real murmuration when a falcon comes near.
struct MurmurationView: View {
    @Environment(Listener.self) private var listener
    @Environment(\.accessibilityReduceMotion) private var isStill
    @State private var flock = Murmuration()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: listener.phase != .listening || listener.isFloating)) { moment in
            Canvas { context, size in
                flock.fly(to: moment.date.timeIntervalSinceReferenceDate, with: listener.pulse.state, isStill: isStill)
                flock.draw(context, size: size)
            }
        }
        .accessibilityHidden(true)
    }
}

final class Murmuration {
    private struct Bird { var along, across, size, angle, phase, pace: Double }

    private var birds: [Bird] = []
    private var time = 0.0
    // All of these change little from one frame to the next, whatever the sound does. This is what keeps the flock from jumping.
    private var level = 0.0, bass = 0.0, beating = 0.0
    private var drift = 0.0, stir = 0.0, flight = 0.0, swing = 0.0
    private var waves: [(age: Double, strength: Double, from: Double)] = []

    func fly(to now: Double, with sound: Pulse.State, isStill: Bool) {
        // After a pause the flock goes on from where it was.
        let step = min(max(now - time, 0), 0.05)
        time = now
        func follow(_ value: inout Double, _ goal: Double, rise: Double, fall: Double) {
            value += (goal - value) * (1 - exp(-step / (goal > value ? rise : fall)))
        }
        let isSilent = now - sound.time > 0.4
        follow(&level, isSilent ? 0 : sound.level, rise: 0.25, fall: 0.9)
        follow(&bass, isSilent || isStill ? 0 : sound.bass, rise: 0.05, fall: 0.3)

        let beats = isStill || isSilent ? [] : sound.beats
        waves = beats.filter { $0.time <= now && now - $0.time < 2 }
            .map { (now - $0.time, $0.strength * min(level * 1.6, 1), $0.id % 2 == 0 ? 0.36 : 0.64) }
        let isBeating = beats.contains { abs($0.time - now) < 1.2 }
        follow(&beating, isBeating ? level : 0, rise: 0.8, fall: 0.8)
        // The flock leans to one side on a beat and to the other on the next.
        if let last = beats.last(where: { $0.time <= now }) {
            let next = beats.first { $0.time > now }?.time ?? last.time + 0.6
            let goal = (Double(last.id) + min((now - last.time) / max(next - last.time, 0.2), 1)) * .pi
            // The nearest way there, and never in one step.
            swing += remainder(goal - swing, 2 * .pi) * (1 - exp(-step / 0.12))
        }
        let calm = isStill ? 0.25 : 1
        drift += step * calm * (0.25 + level * 0.45)
        stir += step * calm * (0.9 + level * 1.6)
        flight += step * calm * (0.006 + level * 0.012)
    }

    func draw(_ context: GraphicsContext, size: CGSize) {
        var path = Path()
        for place in places(in: size) { if let place { path.addPath(Comma.path, transform: place) } }
        context.fill(path, with: .color(.ink))
    }

    /// Where each bird is now; nil for the ones that are too small to see, at both ends of the flock.
    func places(in size: CGSize) -> [CGAffineTransform?] {
        settle(for: size.width)
        // The whole flock opens on the beat itself; the wave needs time to get anywhere.
        let opening = waves.reduce(0) { $0 + Self.rise($1.age) * exp(-$1.age / 0.16) * $1.strength }
        return birds.map { bird in
            let along = (bird.along + flight * (0.8 + bird.pace * 0.4)).truncatingRemainder(dividingBy: 1)
            let end = min(min(along, 1 - along) / 0.07, 1), shown = end * end * (3 - 2 * end)
            guard shown > 0.02 else { return nil }

            var wave = 0.0
            for one in waves {
                let off = (abs(along - one.from) - one.age * 0.85) / 0.085
                if abs(off) < 3 { wave += exp(-off * off) * exp(-one.age / 0.55) * Self.rise(one.age / 2) * one.strength }
            }

            let middle = 0.55 + sin(along * 5.6 - drift * 1.1) * 0.07 + sin(along * 13 + drift * 0.7) * 0.03
                + (along - 0.5) * sin(swing) * beating * 0.18
            let body = pow(sin(.pi * along), 0.6) * (1 + sin(along * 8.3 + drift * 0.9) * 0.3)
            let spread = (0.05 + level * 0.14 + bass * 0.07) * body * (1 + opening * 0.45)
            let turn = bird.phase + stir * bird.pace
            return Comma.placed(
                x: along * size.width + cos(turn) * (3 + level * 5),
                y: size.height * (middle + bird.across * spread - wave * (0.1 + bird.across * 0.04)) + sin(turn * 0.8) * (2 + level * 4),
                size: bird.size * shown * (0.8 + level * 0.25 + opening * 0.15 + min(wave, 1.2) * 0.75),
                angle: bird.angle + sin(turn) * 0.25 + cos(along * 5.6 - drift * 1.1) * 0.35 - wave * 0.8)
        }
    }

    /// From 0 to 1 in the first moments of a beat.
    private static func rise(_ age: Double) -> Double {
        let part = min(max(age / 0.07, 0), 1)
        return part * part * (3 - 2 * part)
    }

    private func settle(for width: Double) {
        let count = Int(min(max(width / 1.35, 260), 1300))
        guard birds.count != count else { return }
        var random = SeededRandom(7)
        // The first birds are the same for every width, so the flock only grows or shrinks with the window.
        birds = (0..<count).map { _ in
            let across = (0..<3).reduce(0) { sum, _ in sum + Double.random(in: -1...1, using: &random) } / 1.6
            let small = Double.random(in: 0...1, using: &random)
            return Bird(along: .random(in: 0..<1, using: &random), across: across, size: 1.3 + small * small * 2.3,
                        angle: 0.9 + .random(in: -0.35...0.35, using: &random),
                        phase: .random(in: 0...(2 * .pi), using: &random), pace: .random(in: 0.5...1, using: &random))
        }
    }
}
