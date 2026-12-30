import Foundation

/// One recognized word with its place in the recording, in seconds.
public struct Word: Codable, Hashable, Sendable {
    public var text: String
    public var start: Double
    public var end: Double
    /// The word takes no space before it.
    public var join: Bool?

    public init(text: String, start: Double, end: Double, join: Bool? = nil) {
        self.text = text
        self.start = start
        self.end = end
        self.join = join
    }
}

/// A line of the transcript: about one sentence, or one subtitle.
public struct Segment: Codable, Hashable, Identifiable, Sendable {
    public var id: Int
    public var start: Double
    public var end: Double
    public var text: String
    /// Empty once the user has edited the text, because the timing no longer matches it.
    public var words: [Word]

    public init(id: Int, start: Double, end: Double, text: String, words: [Word] = []) {
        self.id = id
        self.start = start
        self.end = end
        self.text = text
        self.words = words
    }
}

public struct Transcript: Codable, Hashable, Sendable {
    public var language: String
    public var duration: Double
    public var segments: [Segment]
    /// How loud the sound is along the recording, from 0 to 1, at even steps.
    public var waveform: [Float]?

    public init(language: String, duration: Double, segments: [Segment], waveform: [Float]? = nil) {
        self.language = language
        self.duration = duration
        self.segments = segments
        self.waveform = waveform
    }

    public var text: String { segments.map(\.text).joined(separator: "\n") }

    /// The segment being spoken at a time, or the last one before it.
    public func segmentIndex(at time: Double) -> Int? {
        var low = 0, high = segments.count
        while low < high {
            let mid = (low + high) / 2
            if segments[mid].start <= time { low = mid + 1 } else { high = mid }
        }
        return low == 0 ? nil : low - 1
    }

    /// Where to go on if nobody speaks for a while from this time, or nil if somebody soon does.
    public func speech(after time: Double) -> Double? {
        let current = segmentIndex(at: time)
        let next = (current ?? -1) + 1
        guard segments.indices.contains(next), current.map({ segments[$0].end + 0.4 < time }) ?? true else { return nil }
        let start = segments[next].start - 0.3
        return start - time > 1 ? start : nil
    }
}

/// Groups words, as they arrive, into lines short enough for a subtitle.
public struct Segmenter {
    public static let maxDuration = 6.0
    public static let maxCharacters = 84
    static let pause = 0.8

    private var finished: [Segment] = []
    private var open: [Word] = []

    public init() {}

    /// Every line so far, the unfinished one included.
    public var segments: [Segment] {
        open.isEmpty ? finished : finished + [Self.segment(open, id: finished.count)]
    }

    public mutating func add(_ words: [Word]) {
        for word in words {
            // The paragraph model marks a break with a word that is only a line feed.
            if word.text.allSatisfy(\.isWhitespace) {
                if word.text.contains("\n") { close(open.count) }
                continue
            }
            if let last = open.last, word.start - last.end > Self.pause { close(open.count) }
            if let first = open.first,
               word.end - first.start > Self.maxDuration
                || Self.join(open).count + word.text.count >= Self.maxCharacters {
                close(Self.breakPoint(open))
            }
            open.append(word)
            if let mark = word.text.last, ".?!؟。？！…।".contains(mark) { close(open.count) }
        }
    }

    private mutating func close(_ count: Int) {
        guard count > 0 else { return }
        finished.append(Self.segment(Array(open.prefix(count)), id: finished.count))
        open.removeFirst(count)
    }

    /// A line that is too long is cut after its last comma, unless that leaves only a few words.
    private static func breakPoint(_ words: [Word]) -> Int {
        let comma = words.lastIndex { "،,;؛:、，".contains($0.text.last ?? " ") }
        if let comma, comma + 1 >= max(2, words.count / 3) { return comma + 1 }
        return words.count
    }

    static func join(_ words: [Word]) -> String {
        words.reduce(into: "") { text, word in
            text += (text.isEmpty || word.join == true ? "" : " ") + word.text
        }
    }

    private static func segment(_ words: [Word], id: Int) -> Segment {
        Segment(id: id, start: words[0].start, end: words[words.count - 1].end, text: join(words), words: words)
    }
}
