import Foundation
import UniformTypeIdentifiers

public struct FoundMedia: Hashable, Sendable {
    public var url: URL
    /// The folder it was found in, starting with the one the user picked. nil for a file picked by itself.
    public var folder: String?

    public init(url: URL, folder: String?) {
        self.url = url
        self.folder = folder
    }
}

public enum MediaScanner {
    /// Formats macOS may not know as media, which ffmpeg can read.
    private static let extraExtensions: Set<String> = [
        "mkv", "webm", "avi", "flv", "wmv", "wma", "ogg", "oga", "ogv", "opus", "spx", "mka", "ts", "mts", "m2ts",
        "vob", "3gp", "3g2", "amr", "ape", "wv", "tta", "asf", "rm", "rmvb", "f4v", "mxf", "divx", "ac3", "dts", "caf",
    ]

    /// The usual ones, to show what can be added.
    public static let videoFormats = ["MP4", "MOV", "M4V", "MKV", "WebM", "AVI"]
    public static let audioFormats = ["MP3", "M4A", "WAV", "AAC", "FLAC", "OGG", "Opus"]

    /// False for a format that needs ffmpeg on a Mac that has none.
    public static func canRead(_ format: String) -> Bool {
        !["mkv", "webm", "avi", "ogg", "opus"].contains(format.lowercased()) || FFmpegAudioStream.executable("ffmpeg") != nil
    }

    public static func isVideo(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if ["mkv", "webm", "avi", "flv", "wmv", "ogv", "ts", "mts", "m2ts", "vob", "asf", "rm", "rmvb", "f4v", "mxf", "divx"].contains(ext) { return true }
        return UTType(filenameExtension: ext)?.conforms(to: .movie) ?? false
    }

    public static func isMedia(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if extraExtensions.contains(ext) { return true }
        guard let type = UTType(filenameExtension: ext) else { return false }
        return type.conforms(to: .audiovisualContent) && !type.conforms(to: .playlist)
    }

    /// The media files among `urls` and inside the folders among them, sorted by name as Finder does (2 before 10).
    public static func scan(_ urls: [URL]) -> [FoundMedia] {
        var found: [FoundMedia] = [], seen: Set<String> = []
        func add(_ url: URL, folder: String?) {
            if isMedia(url), seen.insert(url.standardizedFileURL.path).inserted {
                found.append(FoundMedia(url: url, folder: folder))
            }
        }
        for url in urls {
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
                add(url, folder: nil)
                continue
            }
            let root = url.standardizedFileURL.resolvingSymlinksInPath()
            let entries = FileManager.default.enumerator(
                at: root, includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles, .skipsPackageDescendants])
            while let entry = entries?.nextObject() as? URL {
                guard (try? entry.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                let depth = root.pathComponents.count
                let inner = entry.deletingLastPathComponent().resolvingSymlinksInPath().pathComponents.dropFirst(depth)
                add(entry, folder: ([root.lastPathComponent] + inner).joined(separator: "/"))
            }
        }
        return found.sorted {
            let folders = ($0.folder ?? "").localizedStandardCompare($1.folder ?? "")
            if folders != .orderedSame { return folders == .orderedAscending }
            return $0.url.lastPathComponent.localizedStandardCompare($1.url.lastPathComponent) == .orderedAscending
        }
    }
}
