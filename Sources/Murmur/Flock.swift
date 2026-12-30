import SwiftUI

/// The sound of a recording as birds: many where somebody speaks, none in the silences.
/// Only the ones around the playhead stir, and slowly; the rest sit still and are drawn from ready-made shapes.
final class Flock {
    private struct Bird { var x, y, size, angle, phase, pace: Double }
    private struct Group {
        var birds: [Bird]
        var shape: Path
    }

    private static let groupWidth = 24.0
    /// How far from the playhead birds stir.
    private static let reach = 150.0

    private var groups: [Group] = []
    private var source: (levels: [Float], heard: Double, size: CGSize)?

    private func settle(_ levels: [Float], heard: Double, size: CGSize) {
        if let source, source.heard == heard, source.size == size, source.levels == levels { return }
        source = (levels, heard, size)
        groups = Array(repeating: Group(birds: [], shape: Path()), count: Int(size.width / Self.groupWidth) + 1)
        guard !levels.isEmpty, size.width > 0 else { return }
        let step = size.width * heard / Double(levels.count)
        for (index, level) in levels.enumerated() where level > 0.1 {
            var random = Self.random(index)
            let wanted = pow(Double(level), 1.3) * step * 2.3 + Double.random(in: 0..<1, using: &random)
            for _ in 0..<Int(wanted) {
                let bird = Self.bird(x: (Double(index) + .random(in: 0..<1, using: &random)) * step, level: Double(level), height: size.height, &random)
                let group = min(Int(bird.x / Self.groupWidth), groups.count - 1)
                groups[group].birds.append(bird)
                groups[group].shape.addPath(Comma.path, transform: Comma.placed(x: bird.x, y: bird.y, size: bird.size, angle: bird.angle))
            }
        }
    }

    /// Neighbours must not get similar numbers, or the same birds show up again beside each other.
    private static func random(_ index: Int) -> SeededRandom {
        var random = SeededRandom(index)
        return SeededRandom(Int(truncatingIfNeeded: random.next()))
    }

    private static func bird(x: Double, level: Double, height: Double, _ random: inout SeededRandom) -> Bird {
        let spread = (0..<3).reduce(0) { sum, _ in sum + Double.random(in: -0.5...0.5, using: &random) } / 1.5
        let small = Double.random(in: 0...1, using: &random)
        return Bird(x: x, y: height * (0.55 + sin(x / 170) * 0.09 + sin(x / 61) * 0.03 + spread * (0.12 + level * 0.34)),
                    size: 1.2 + small * small * 2.1, angle: 0.9 + sin(x / 120) * 0.5 + .random(in: -0.45...0.45, using: &random),
                    phase: .random(in: 0...(2 * .pi), using: &random), pace: .random(in: 0.3...0.7, using: &random))
    }

    /// `stir` is 0 while nothing plays, and 1 while it does.
    func draw(_ context: GraphicsContext, size: CGSize, levels: [Float], heard: Double, played: Double, stir: Double, time: Double) {
        settle(levels, heard: heard, size: size)
        let head = played * size.width
        var past = Path(), future = Path()
        for (index, group) in groups.enumerated() where !group.birds.isEmpty {
            let start = Double(index) * Self.groupWidth, end = start + Self.groupWidth
            let isStill = stir == 0 || start > head + Self.reach || end < head - Self.reach
            if isStill, head >= end || head <= start {
                context.fill(group.shape, with: .color(.ink.opacity(head >= end ? 1 : 0.36)))
                continue
            }
            for bird in group.birds {
                let near = exp(-pow((bird.x - head) / 62, 2)) * stir
                let place = Comma.placed(x: bird.x + cos(bird.phase + time * bird.pace) * near * 9,
                                         y: bird.y + sin(bird.phase * 1.7 + time * bird.pace * 0.8) * near * 8,
                                         size: bird.size * (1 + near * 0.4), angle: bird.angle + sin(bird.phase + time * bird.pace) * near * 0.3)
                if bird.x <= head { past.addPath(Comma.path, transform: place) } else { future.addPath(Comma.path, transform: place) }
            }
        }
        context.fill(past, with: .color(.ink))
        context.fill(future, with: .color(.ink.opacity(0.36)))
    }

    /// The birds of one moment of a live recording, which drifts to the left while new ones arrive.
    static func drawLive(_ context: GraphicsContext, size: CGSize, sounds: [Recorder.Sound], head: Double, elapsed: Double, isStill: Bool) {
        let speed = 16.0
        var path = Path()
        for sound in sounds where sound.level > 0.1 {
            let age = elapsed - sound.time
            guard age >= 0, head - age * speed > -10 else { continue }
            var random = random(sound.id)
            // They get smaller on their way out, so that none is cut off or gone at once.
            let leaving = min(max((head - age * speed) / 60, 0), 1)
            for _ in 0..<Int(pow(Double(sound.level), 1.3) * 4.5 + .random(in: 0..<1, using: &random)) {
                // The wave the flock sits on travels with it.
                let bird = bird(x: Double(sound.id) * speed / 10, level: Double(sound.level), height: size.height, &random)
                let arrival = isStill ? 1 : min(age / 1.4, 1), settled = 1 - pow(1 - arrival, 3)
                let near = isStill ? 0 : exp(-pow(age * speed / 62, 2))
                let turn = bird.phase + elapsed * bird.pace
                path.addPath(Comma.path, transform: Comma.placed(
                    x: head - age * speed + .random(in: -4...4, using: &random) + cos(turn) * near * 8,
                    y: bird.y - (1 - settled) * 16 + sin(turn * 0.8) * near * 7,
                    size: bird.size * settled * leaving, angle: bird.angle + sin(turn) * near * 0.3))
            }
        }
        context.fill(path, with: .color(.ink))
    }
}

/// The whole recording, to look at and to jump around in.
struct FlockTimeline: View {
    let levels: [Float]
    /// How much of the recording has been listened to so far.
    let heard: Double
    let duration: Double

    @Environment(Player.self) private var player
    @Environment(\.accessibilityReduceMotion) private var isStill
    @State private var flock = Flock()
    @State private var hover: Double?
    /// When playing last started or stopped. The birds calm down for a moment before the drawing stops.
    @State private var turned = Date.distantPast
    @State private var isMoving = false

    private static let calming = 1.4
    /// Birds at the ends of a recording reach this far outside of it.
    private static let overhang = 12.0

    var body: some View {
        HStack(spacing: 20) {
            VStack(spacing: 6) {
                Button(player.isPlaying ? "Pause" : "Play", systemImage: player.isPlaying ? "pause.fill" : "play.fill") { player.toggle() }
                    .labelStyle(.iconOnly)
                    .font(.system(size: 30))
                    .frame(width: 44, height: 44)
                    .contentShape(.rect)
                    .contentTransition(.symbolEffect(.replace))
                    .buttonStyle(.plain)
                    .opacity(player.isPlayable ? 1 : 0.35)
                    .disabled(!player.isPlayable)
                    .help(player.isPlayable ? "Play or pause (Space)" : "macOS can’t play this format. The transcript still works.")
                speedMenu
            }
            GeometryReader { area in
                let head = min(player.time / length, 1) * area.size.width
                TimelineView(.animation(minimumInterval: 1 / 20, paused: !isMoving)) { moment in
                    Canvas { context, _ in
                        var context = context
                        context.translateBy(x: Self.overhang, y: Self.overhang)
                        flock.draw(context, size: area.size, levels: levels, heard: heard, played: player.time / length,
                                   stir: stir(at: moment.date), time: moment.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 10_000))
                    }
                    .padding(-Self.overhang)
                }
                .overlay {
                    ZStack(alignment: .topLeading) {
                        Color.clear
                        if let hover {
                            Rectangle().fill(Color.ink.opacity(0.35)).frame(width: 1).offset(x: hover * area.size.width)
                            flag(hover * length, at: hover * area.size.width, in: area.size.width, isHead: false)
                                .frame(maxHeight: .infinity, alignment: .bottom)
                        }
                        Rectangle().fill(Color.ink).frame(width: 1).offset(x: head)
                        flag(player.time, at: head, in: area.size.width, isHead: true)
                    }
                }
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                    player.seek(to: min(max(drag.location.x / area.size.width, 0), 1) * length)
                })
                .onContinuousHover { phase in
                    if case .active(let place) = phase { hover = min(max(place.x / area.size.width, 0), 1) } else { hover = nil }
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Position")
            .accessibilityValue(clock(player.time))
            .accessibilityAdjustableAction { player.skip($0 == .increment ? 5 : -5) }
        }
        .onChange(of: player.isPlaying) { turned = .now }
        .task(id: player.isPlaying) {
            if player.isPlaying { return isMoving = !isStill }
            try? await Task.sleep(for: .seconds(Self.calming))
            if !Task.isCancelled { isMoving = false }
        }
    }

    private var length: Double { max(duration, 0.1) }

    private func stir(at date: Date) -> Double {
        guard isMoving else { return 0 }
        let part = min(max(date.timeIntervalSince(turned) / Self.calming, 0), 1)
        let eased = part * part * (3 - 2 * part)
        return player.isPlaying ? eased : 1 - eased
    }

    private func flag(_ time: Double, at x: Double, in width: Double, isHead: Bool) -> some View {
        Text(clock(time))
            .font(.ui(14))
            .foregroundStyle(isHead ? Color.page : Color.ink)
            .padding(.horizontal, 8)
            .frame(height: 24)
            .background(isHead ? Color.ink : .clear)
            .fixedSize()
            .frame(width: 0, alignment: x > width - 70 ? .trailing : .leading)
            .offset(x: x)
    }

    private var speedMenu: some View {
        @Bindable var player = player
        return Menu {
            Picker("Speed", selection: $player.rate) {
                ForEach([0.75, 1, 1.25, 1.5, 2] as [Float], id: \.self) { Text(speed($0)).tag($0) }
            }
            .pickerStyle(.inline)
            Toggle("Skip Silences", isOn: $player.skipsSilences)
        } label: {
            Text(speed(player.rate))
        }
        .menuStyle(.button).wordButton(14).menuIndicator(.hidden).fixedSize()
        .help("Speed and silences")
    }

    private func speed(_ rate: Float) -> String { String(format: "%g×", rate) }
}
