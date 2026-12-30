import Foundation
import Synchronization

/// How the sound moves right now. The audio thread writes it and the screen reads it for every frame.
public final class Pulse: Sendable {
    public struct Beat: Sendable, Equatable {
        /// Counts the beats.
        public var id: Int
        /// When it is heard, in seconds since the reference date. This can still be to come.
        public var time: Double
        /// From 0 to 1; low when it isn't sure that this is a beat.
        public var strength: Double
    }

    public struct State: Sendable {
        /// Loudness from 0 to 1.
        public var level = 0.0
        /// How loud the lowest notes and the drums are, from 0 to 1.
        public var bass = 0.0
        /// The last beats, and often the next one.
        public var beats: [Beat] = []
        /// When there was sound last, in seconds since the reference date.
        public var time = 0.0
    }

    private struct Inside {
        var state = State()
        var tracker = BeatTracker()
        var count = 0
        var delay = 0.0
    }

    private let inside = Mutex(Inside())

    public init() {}

    public var state: State { inside.withLock { $0.state } }

    /// How long the sound takes from here to the ears; over Bluetooth this is easy to notice.
    public func setDelay(_ seconds: Double) { inside.withLock { $0.delay = seconds } }

    /// `time` is when the last of the samples was played.
    public func hear(_ samples: [Float], at time: Double) {
        inside.withLock { inside in
            let beats = inside.tracker.push(samples), now = time + inside.delay
            inside.state.level = Double(Microphone.level(samples))
            inside.state.bass = Double(inside.tracker.bass)
            inside.state.time = now
            for beat in beats {
                inside.count += 1
                let strength = min(max((inside.tracker.steadiness - 0.2) / 0.25, 0.3), 1)
                inside.state.beats.append(Beat(id: inside.count, time: now + beat - inside.tracker.heard, strength: strength))
            }
            if inside.state.beats.count > 8 { inside.state.beats.removeFirst() }
        }
    }
}
