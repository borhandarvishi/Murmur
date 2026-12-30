import Foundation

/// A transcript cut into short lines that can be shown large, a few words at a time.
public enum Lyrics {
    public struct Line: Hashable, Identifiable, Sendable {
        /// Stays the same while the line grows.
        public var id: Int
        /// Words with the marks and endings that belong to them.
        public var words: [String]
        public var text: String { words.joined(separator: " ") }
    }

    /// No line is longer than `limit` letters, unless it is a single word.
    public static func lines(of segments: some Collection<Segment>, limit: Int = 34) -> [Line] {
        segments.flatMap { segment in
            var lines: [Line] = []
            var length = 0
            for word in whole(segment.words) {
                if lines.isEmpty || length + 1 + word.count > limit {
                    lines.append(Line(id: segment.id * 100 + lines.count, words: []))
                    length = -1
                }
                lines[lines.count - 1].words.append(word)
                length += 1 + word.count
            }
            return lines
        }
    }

    private static func whole(_ words: [Word]) -> [String] {
        words.reduce(into: []) { whole, word in
            if word.join == true, !whole.isEmpty { whole[whole.count - 1] += word.text } else { whole.append(word.text) }
        }
    }
}
