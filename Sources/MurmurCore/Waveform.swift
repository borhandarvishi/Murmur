/// Measures how loud a recording is while it passes by.
struct Waveform {
    private static let step = sampleRate / 10
    private static let maxLevels = 1200

    private var powers: [Float] = []
    private var sum: Float = 0
    private var count = 0

    mutating func add(_ samples: [Float]) {
        for sample in samples {
            sum += sample * sample
            count += 1
            if count == Self.step {
                powers.append((sum / Float(count)).squareRoot())
                (sum, count) = (0, 0)
            }
        }
    }

    /// At most `maxLevels` values, stretched so that the loudest is 1.
    var levels: [Float] {
        let size = max(1, (powers.count + Self.maxLevels - 1) / Self.maxLevels)
        let loudest = max(powers.max() ?? 0, 0.01) * 0.8
        return stride(from: 0, to: powers.count, by: size).map { start in
            let group = powers[start..<min(start + size, powers.count)]
            return min(group.reduce(0, +) / Float(group.count) / loudest, 1)
        }
    }
}
