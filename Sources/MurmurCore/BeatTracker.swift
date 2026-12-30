import Foundation

/// Finds the beat in music while it plays, and says when the next one will come, so that nothing has to run after it.
///
/// Every 10 ms it measures how much louder the sound became. The spacing at which these jumps repeat is the tempo,
/// and the chain of jumps that fits this spacing best gives the beats.
public struct BeatTracker: Sendable {
    /// Steps a second.
    static let rate = 100
    private static let hop = sampleRate / rate
    private static let memory = 6 * rate

    /// Seconds from one beat to the next, or nil while there is no steady beat, for example in speech.
    public private(set) var period: Double?
    /// How loud the lowest notes and the drums are, from 0 to 1.
    public private(set) var bass: Float = 0

    /// How much the sound repeats itself: about 0.1 for speech, 0.4 to 1 for most music with drums.
    public private(set) var steadiness = 0.0

    private var waiting: [Float] = []
    /// Counts the steps since the start.
    private var step = 0
    // The sound split by pitch: below 120 Hz, 400 Hz, 1600 Hz, and the rest.
    private var low: [Float] = [0, 0, 0]
    private var smooth: [Float] = [0, 0, 0, 0]
    private var before: [[Float]] = Array(repeating: [0, 0, 0, 0], count: 3)
    private static let share: [Float] = [120, 400, 1600].map { 1 - exp(-2 * .pi * $0 / Float(sampleRate)) }

    /// How much louder it became in each step.
    private var jumps: [Float] = []
    /// How well a beat in this step continues the beats before it.
    private var scores: [Float] = []
    private var spacing = 50.0
    private var lastBeat = 0
    private var nextBeat = 0
    private var isSteady = false

    public init() {}

    /// Seconds of sound heard so far.
    public var heard: Double { Double(step * Self.hop + waiting.count) / Double(sampleRate) }

    /// The times of the beats that were found to come, in seconds of sound. Each is told once, about half a beat before.
    public mutating func push(_ samples: [Float]) -> [Double] {
        waiting += samples
        var beats: [Double] = [], start = 0
        while waiting.count - start >= Self.hop {
            if let beat = advance(waiting[start..<start + Self.hop]) { beats.append(Double(beat) / Double(Self.rate)) }
            start += Self.hop
        }
        waiting.removeFirst(start)
        return beats
    }

    private mutating func advance(_ samples: ArraySlice<Float>) -> Int? {
        let jump = jump(samples)
        jumps.append(jump)
        scores.append(jump * 0.1 + (best(at: scores.count, in: scores, spacing: spacing) ?? 0) * 0.9)
        if jumps.count > Self.memory {
            jumps.removeFirst()
            scores.removeFirst()
        }
        step += 1
        if step % (Self.rate / 2) == 0 { findTempo() }
        guard isSteady else { return nil }
        if step >= nextBeat { lastBeat = nextBeat }
        // Half a beat after one, the next can be told.
        guard lastBeat == nextBeat, Double(step - lastBeat) >= spacing / 2 else { return nil }
        nextBeat = predicted()
        return nextBeat
    }

    private mutating func jump(_ samples: ArraySlice<Float>) -> Float {
        var energy: [Float] = [0, 0, 0, 0]
        for sample in samples {
            var under: Float = 0
            for band in 0..<3 {
                low[band] += (sample - low[band]) * Self.share[band]
                energy[band] += (low[band] - under) * (low[band] - under)
                under = low[band]
            }
            energy[3] += (sample - under) * (sample - under)
        }
        var now: [Float] = [0, 0, 0, 0], jump: Float = 0
        for band in 0..<4 {
            smooth[band] += (energy[band] / Float(Self.hop) - smooth[band]) * 0.45
            now[band] = log10(1 + smooth[band] * 20_000)
            jump += max(now[band] - before[0][band], 0) * (band == 0 ? 2 : 1)
        }
        before.removeFirst()
        before.append(now)
        bass = min(now[0] / 2.8, 1)
        return jump
    }

    /// The best score about one spacing before a step.
    private func best(at step: Int, in scores: [Float], spacing: Double) -> Float? {
        let from = max(step - Int(spacing * 2), 0), to = step - Int(spacing / 2)
        guard from < to else { return nil }
        var best: Float = 0
        for earlier in from..<to {
            let off = log(Double(step - earlier) / spacing) * 5
            best = max(best, scores[earlier] * Float(exp(-off * off / 2)))
        }
        return best
    }

    /// Lets the scores run on without sound, and takes the step where a beat fits best.
    private func predicted() -> Int {
        var ahead = scores
        let offset = step - scores.count, count = Int(spacing.rounded())
        for _ in 0..<count { ahead.append(best(at: ahead.count, in: ahead, spacing: spacing) ?? 0) }
        var top = (score: -Float.infinity, step: step + count / 2)
        for index in scores.count..<ahead.count {
            let off = (Double(index + offset - lastBeat) - spacing) / (spacing / 5)
            let score = ahead[index] * Float(exp(-off * off / 2))
            if score > top.score { top = (score, index + offset) }
        }
        return max(top.step, step + 1)
    }

    /// Compares the jumps with themselves some time later: where they agree most is the tempo, from 60 to 180 beats a minute.
    private mutating func findTempo() {
        guard jumps.count >= 3 * Self.rate else { return }
        let mean = jumps.reduce(0, +) / Float(jumps.count), x = jumps.map { $0 - mean }
        func likeness(_ lag: Int) -> Double {
            guard lag < x.count * 2 / 3 else { return 0 }
            var sum: Float = 0
            for index in lag..<x.count { sum += x[index] * x[index - lag] }
            return Double(sum) / Double(x.count - lag)
        }
        let whole = likeness(0)
        guard whole > 1e-7 else { (isSteady, period, steadiness) = (false, nil, 0); return }
        let shortest = 33, longest = 100
        let near = (0...longest * 2 + 1).map { $0 < shortest - 1 ? 0 : likeness($0) / whole }
        func fit(_ lag: Int) -> Double {
            let off = log2(Double(lag) / 50) / 0.9
            // The tempo that was found before stays, unless another fits clearly better.
            let kept = isSteady && abs(Double(lag) - spacing) < 3 ? 1.25 : 1
            let double = max(near[lag * 2 - 1], near[lag * 2], near[lag * 2 + 1])
            return (near[lag] + double * 0.6) * exp(-off * off / 2) * kept
        }
        let lag = (shortest...longest).max { fit($0) < fit($1) }!
        let agreement = (near[lag] + max(near[lag * 2 - 1], near[lag * 2], near[lag * 2 + 1])) / 2
        // The top lies between the steps.
        let (left, middle, right) = (near[lag - 1], near[lag], near[lag + 1]), bend = left - 2 * middle + right
        let found = Double(lag) + (bend < 0 ? min(max((left - right) / (2 * bend), -0.5), 0.5) : 0)
        steadiness = agreement
        let wasSteady = isSteady
        isSteady = agreement > (wasSteady ? 0.2 : 0.31)
        period = isSteady ? found / Double(Self.rate) : nil
        spacing = isSteady ? found : 50
        guard isSteady, !wasSteady else { return }
        let recent = scores.suffix(Int(spacing))
        lastBeat = step - scores.count + (recent.indices.max { scores[$0] < scores[$1] } ?? scores.count)
        nextBeat = lastBeat
    }

}
