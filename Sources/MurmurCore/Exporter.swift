import Foundation

public enum ExportFormat: String, CaseIterable, Codable, Identifiable, Sendable {
    case timedText, text, srt, vtt, csv, json

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .timedText: "Text with times"
        case .text: "Plain text"
        case .srt: "SRT subtitles"
        case .vtt: "Web subtitles"
        case .csv: "Spreadsheet"
        case .json: "JSON, every word"
        }
    }

    /// What follows the media file's own name.
    public var suffix: String {
        switch self {
        case .timedText: "timed.txt"
        case .text: "txt"
        case .srt, .vtt, .csv, .json: rawValue
        }
    }
}

/// A transcript with what an export needs to know about its media file.
public struct ExportSource: Sendable {
    public var file: URL
    public var folder: String?
    public var transcript: Transcript

    public init(file: URL, folder: String?, transcript: Transcript) {
        self.file = file
        self.folder = folder
        self.transcript = transcript
    }
}

public enum Exporter {
    // MARK: Contents

    public static func render(_ source: ExportSource, as format: ExportFormat) throws -> String {
        let segments = source.transcript.segments
        switch format {
        case .text: return source.transcript.text + "\n"
        case .timedText: return segments.map { "[\(clock($0.start))] \($0.text)\n" }.joined()
        case .srt:
            return zip(1..., cues(segments)).map { number, cue in
                "\(number)\n\(stamp(cue.start, ",")) --> \(stamp(cue.end, ","))\n\(cue.text)\n"
            }.joined(separator: "\n")
        case .vtt:
            return "WEBVTT\n\n" + cues(segments).map { cue in
                let text = cue.text.replacing("&", with: "&amp;").replacing("<", with: "&lt;")
                return "\(stamp(cue.start, ".")) --> \(stamp(cue.end, "."))\n\(text)\n"
            }.joined(separator: "\n")
        case .csv:
            // Excel needs the byte order mark to read the file as UTF-8.
            return "\u{FEFF}" + csvRow(["file", "start", "end", "text"]) + segments.map {
                csvRow([source.file.lastPathComponent, stamp($0.start, "."), stamp($0.end, "."), $0.text])
            }.joined()
        case .json:
            struct File: Encodable { var file: String; var language: String; var duration: Double; var segments: [Segment] }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            let file = File(file: source.file.lastPathComponent, language: source.transcript.language,
                            duration: source.transcript.duration, segments: segments)
            return String(decoding: try encoder.encode(file), as: UTF8.self) + "\n"
        }
    }

    /// All transcripts one after another, each under its file's name.
    public static func combined(_ sources: [ExportSource], timed: Bool) -> String {
        sources.map { source in
            let name = source.file.lastPathComponent
            let body = timed
                ? source.transcript.segments.map { "[\(clock($0.start))] \($0.text)" }.joined(separator: "\n")
                : source.transcript.text
            return "\(name)  (\(clock(source.transcript.duration)))\n\(String(repeating: "─", count: 40))\n\(body)\n"
        }.joined(separator: "\n\n")
    }

    // MARK: Files

    public struct Plan: Sendable {
        public var url: URL
        public var source: ExportSource
        public var format: ExportFormat
    }

    /// One file per transcript and format, named after the media file. `destination` nil: beside the media file.
    public static func plan(_ sources: [ExportSource], formats: [ExportFormat], destination: URL?) -> [Plan] {
        var taken: Set<String> = []
        return sources.flatMap { source in
            var folder = destination ?? source.file.deletingLastPathComponent()
            if destination != nil, let inner = source.folder { folder.append(path: inner) }
            let base = source.file.deletingPathExtension().lastPathComponent
            // "talk.mp4" and "talk.mov" side by side would otherwise write the same files.
            let clash = formats.contains { taken.contains(folder.appending(path: "\(base).\($0.suffix)").path.lowercased()) }
            let name = clash ? source.file.lastPathComponent : base
            return formats.map { format in
                let url = unused(folder.appending(path: "\(name).\(format.suffix)")) { taken.contains($0.path.lowercased()) }
                taken.insert(url.path.lowercased())
                return Plan(url: url, source: source, format: format)
            }
        }
    }

    /// Writes the files and returns where they are. An existing file is kept unless `replace` is set.
    @discardableResult
    public static func write(_ plans: [Plan], replace: Bool) throws -> [URL] {
        try plans.map { plan in
            let exists = { (url: URL) in FileManager.default.fileExists(atPath: url.path) }
            let url = replace ? plan.url : unused(plan.url, isTaken: exists)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(render(plan.source, as: plan.format).utf8).write(to: url, options: .atomic)
            return url
        }
    }

    /// `url`, or the first "name 2.srt", "name 3.srt", … that is free.
    public static func unused(_ url: URL, isTaken: (URL) -> Bool) -> URL {
        guard isTaken(url) else { return url }
        let name = url.lastPathComponent
        let dot = name.hasSuffix(".timed.txt") ? name.index(name.endIndex, offsetBy: -10) : name.lastIndex(of: ".") ?? name.endIndex
        for number in 2... {
            let next = url.deletingLastPathComponent().appending(path: "\(name[..<dot]) \(number)\(name[dot...])")
            if !isTaken(next) { return next }
        }
        return url
    }

    // MARK: Pieces

    /// Subtitles that vanish too fast can't be read: at least a second, without running into the next one.
    private static func cues(_ segments: [Segment]) -> [Segment] {
        segments.indices.map { index in
            var cue = segments[index]
            let next = index + 1 < segments.count ? segments[index + 1].start : .infinity
            cue.end = max(cue.end, min(cue.start + 1, next))
            return cue
        }
    }

    /// 00:01:23
    public static func clock(_ time: Double) -> String { String(stamp(time, ".").dropLast(4)) }

    /// 00:01:23,456
    static func stamp(_ time: Double, _ point: String) -> String {
        let ms = Int((max(time, 0) * 1000).rounded())
        return String(format: "%02d:%02d:%02d%@%03d", ms / 3_600_000, ms / 60_000 % 60, ms / 1000 % 60, point, ms % 1000)
    }

    private static func csvRow(_ fields: [String]) -> String {
        fields.map { field in
            field.contains { ",\"\r\n".contains($0) } ? "\"\(field.replacing("\"", with: "\"\""))\"" : field
        }.joined(separator: ",") + "\r\n"
    }
}
