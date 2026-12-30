import Foundation
import Observation
import MurmurCore

enum Power: String, CaseIterable, Identifiable {
    case quiet, balanced, fast

    var id: String { rawValue }
    var title: String {
        switch self {
        case .quiet: "Quiet"
        case .balanced: "Balanced"
        case .fast: "Fast"
        }
    }
    var explanation: String {
        switch self {
        case .quiet: "One file on the efficiency cores. Slower, but your Mac stays cool and free."
        case .balanced: "Two files at once. Leaves room for your other work."
        case .fast: "Four files at once. Uses everything your Mac has."
        }
    }
    var files: Int { self == .quiet ? 1 : self == .balanced ? 2 : 4 }
    var threads: Int { self == .quiet ? 1 : 2 }
}

/// The user's preferences, kept in UserDefaults.
@Observable final class Preferences {
    static let automatic = "auto"
    private let store = UserDefaults.standard

    var power: Power { didSet { store.set(power.rawValue, forKey: "power") } }
    /// A language code, or `automatic`.
    var language: String { didSet { store.set(language, forKey: "language") } }
    var recordingLanguage: String { didSet { store.set(recordingLanguage, forKey: "recordingLanguage") } }
    var vocabulary: String { didSet { store.set(vocabulary, forKey: "vocabulary") } }
    var formats: Set<ExportFormat> { didSet { store.set(formats.map(\.rawValue), forKey: "formats") } }
    var autoExport: Bool { didSet { store.set(autoExport, forKey: "autoExport") } }
    /// nil: beside each media file.
    var exportFolder: URL? { didSet { store.set(exportFolder?.path, forKey: "exportFolder") } }
    var settingsTab = "general"

    init() {
        power = Power(rawValue: store.string(forKey: "power") ?? "") ?? .balanced
        language = store.string(forKey: "language") ?? Self.automatic
        recordingLanguage = store.string(forKey: "recordingLanguage") ?? Self.systemLanguage
        vocabulary = store.string(forKey: "vocabulary") ?? ""
        formats = (store.stringArray(forKey: "formats")).map { Set($0.compactMap(ExportFormat.init)) } ?? [.timedText, .srt]
        autoExport = store.bool(forKey: "autoExport")
        exportFolder = store.string(forKey: "exportFolder").map { URL(filePath: $0) }
    }

    /// The first of the Mac's languages that Murmur knows without a download.
    private static var systemLanguage: String {
        let installed = Folders.models.installedLanguages
        return Locale.preferredLanguages.lazy.compactMap { Locale(identifier: $0).language.languageCode?.identifier }
            .first(where: installed.contains) ?? "en"
    }

    var sortedFormats: [ExportFormat] { ExportFormat.allCases.filter(formats.contains) }
}

enum Folders {
    static let support = URL.applicationSupportDirectory.appending(path: "Murmur")
    static let transcripts = support.appending(path: "Transcripts")
    static let recordings = URL.musicDirectory.appending(path: "Murmur")
    static let models = ModelFiles(
        bundled: Bundle.main.resourceURL!.appending(path: "Models"), downloaded: support.appending(path: "Models"))
}
