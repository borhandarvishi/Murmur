import Foundation

public enum MurmurError: LocalizedError, Equatable {
    case missingFile
    case noAudio
    case noMicrophone
    case noSystemSound
    case unsupported(String)
    case needsFFmpeg
    case languageNotInstalled(String)
    case engine(String)
    case download(String)

    public var errorDescription: String? {
        switch self {
        case .missingFile: "The file is gone. It may have been moved or deleted."
        case .noAudio: "This file has no sound."
        case .noMicrophone: "No microphone was found."
        case .noSystemSound: "macOS didn’t let Murmur listen to this Mac’s sound."
        case .unsupported(let detail): "The sound of this file can’t be read. \(detail)"
        case .needsFFmpeg: "macOS can’t read this format. Install ffmpeg and Murmur will use it."
        case .languageNotInstalled(let code): "\(LanguageCatalog.name(code)) isn’t downloaded yet."
        case .engine(let detail): "The speech engine failed: \(detail)"
        case .download(let detail): "The download didn’t finish. \(detail)"
        }
    }
}
