import AppKit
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
        case .quiet: "One file at a time. The Mac stays cool."
        case .balanced: "Two files at a time."
        case .fast: "Four files at a time, with all the Mac has."
        }
    }
    var files: Int { self == .quiet ? 1 : self == .balanced ? 2 : 4 }
    var threads: Int { self == .quiet ? 1 : 2 }
}

/// Light is a sunrise, dark is a sunset.
enum Look: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: String { rawValue }
    var title: String { self == .system ? "Same as Mac" : self == .light ? "Sunrise" : "Sunset" }

    func apply() {
        NSApp.appearance = switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

/// The user's preferences, kept in UserDefaults.
@Observable final class Preferences {
    static let automatic = "auto"
    private let store = UserDefaults.standard

    var power: Power { didSet { store.set(power.rawValue, forKey: "power") } }
    /// A language code, or `automatic`.
    var language: String { didSet { store.set(language, forKey: "language") } }
    /// The languages chosen last, for quick choosing.
    private(set) var recentLanguages: [String] { didSet { store.set(recentLanguages, forKey: "recentLanguages") } }
    /// How many projects the library shows at once.
    var pageSize: Int { didSet { store.set(pageSize, forKey: "pageSize") } }
    var look: Look { didSet { store.set(look.rawValue, forKey: "look"); look.apply() } }
    var recordingLanguage: String { didSet { store.set(recordingLanguage, forKey: "recordingLanguage") } }
    var listeningLanguage: String { didSet { store.set(listeningLanguage, forKey: "listeningLanguage") } }
    /// Listening shows its text over other apps instead of in the window.
    var floats: Bool { didSet { store.set(floats, forKey: "floats") } }
    var vocabulary: String { didSet { store.set(vocabulary, forKey: "vocabulary") } }
    var formats: Set<ExportFormat> { didSet { store.set(formats.map(\.rawValue), forKey: "formats") } }
    var autoExport: Bool { didSet { store.set(autoExport, forKey: "autoExport") } }
    /// nil: beside each media file.
    var exportFolder: URL? { didSet { store.set(exportFolder?.path, forKey: "exportFolder") } }
    var settingsTab = "general"

    init() {
        power = Power(rawValue: store.string(forKey: "power") ?? "") ?? .balanced
        language = store.string(forKey: "language") ?? Self.automatic
        recentLanguages = store.stringArray(forKey: "recentLanguages") ?? Self.firstLanguages
        pageSize = store.object(forKey: "pageSize") as? Int ?? 10
        look = Look(rawValue: store.string(forKey: "look") ?? "") ?? .system
        recordingLanguage = store.string(forKey: "recordingLanguage") ?? Self.systemLanguage
        listeningLanguage = store.string(forKey: "listeningLanguage") ?? store.string(forKey: "recordingLanguage") ?? Self.systemLanguage
        floats = store.bool(forKey: "floats")
        vocabulary = store.string(forKey: "vocabulary") ?? ""
        formats = (store.stringArray(forKey: "formats")).map { Set($0.compactMap(ExportFormat.init)) } ?? [.timedText, .srt]
        autoExport = store.bool(forKey: "autoExport")
        exportFolder = store.string(forKey: "exportFolder").map { URL(filePath: $0) }
    }

    /// English and the Mac's own languages, whether they are here yet or not.
    private static var firstLanguages: [String] {
        let own = Locale.preferredLanguages.compactMap { Locale(identifier: $0).language.languageCode?.identifier }
            .compactMap(LanguageCatalog.language(closestTo:))
        return own.reduce(into: ["en"]) { if $0.count < 4, !$0.contains($1) { $0.append($1) } }
    }

    /// The first of the Mac's languages that Murmur knows without a download.
    private static var systemLanguage: String {
        let installed = Folders.models.installedLanguages
        return Locale.preferredLanguages.lazy.compactMap { Locale(identifier: $0).language.languageCode?.identifier }
            .first(where: installed.contains) ?? "en"
    }

    func remember(_ language: String) {
        guard language != Self.automatic, !recentLanguages.contains(language) else { return }
        recentLanguages = [language] + recentLanguages.prefix(3)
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
