import Foundation

public enum TextSearch {
    /// The words around the first match, or nil if there is none.
    public static func excerpt(of text: String, around query: String, reach: Int = 45) -> String? {
        guard !query.isEmpty, let match = text.localizedStandardRange(of: query) else { return nil }
        var start = text.index(match.lowerBound, offsetBy: -reach, limitedBy: text.startIndex) ?? text.startIndex
        var end = text.index(match.upperBound, offsetBy: reach, limitedBy: text.endIndex) ?? text.endIndex
        // Not in the middle of a word.
        if start > text.startIndex { start = text[start..<match.lowerBound].firstIndex(where: \.isWhitespace) ?? match.lowerBound }
        if end < text.endIndex { end = text[match.upperBound..<end].lastIndex(where: \.isWhitespace) ?? match.upperBound }
        let words = text[start..<end].split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return (start > text.startIndex ? "… " : "") + words + (end < text.endIndex ? " …" : "")
    }
}
