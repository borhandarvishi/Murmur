import AppKit
import SwiftUI
import MurmurCore

struct Folder: Codable, Identifiable, Hashable {
    var id = UUID()
    var name: String
}

/// One media file and its transcript.
@Observable final class MediaItem: Identifiable {
    enum State: Codable, Equatable { case waiting, working, done, failed(String) }

    /// What is saved about an item; the transcript has its own file.
    struct Record: Codable {
        var id: UUID
        var path: String
        var bookmark: Data?
        var folder: String?
        var language: String?
        var state: State
        var duration: Double
        var detectedLanguage: String?
        var missingLanguage: String?
        var addedAt: Date?
        var place: UUID?
        var givenTitle: String?
        var sketch: [Float]?
    }

    enum Kind { case video, audio, recording }

    let id: UUID
    private(set) var url: URL
    private let bookmark: Data?
    /// Where it was inside a folder that was added as a whole.
    let folder: String?
    let kind: Kind
    let addedAt: Date
    /// The folder in the app it is kept in.
    var place: UUID?
    var givenTitle: String?
    /// The waveform in a few strokes.
    private(set) var sketch: [Float]?
    /// nil: choose by listening.
    var language: String?
    var state: State
    var progress = 0.0
    var duration: Double
    var detectedLanguage: String?
    /// The file failed only because this language has to be downloaded first.
    var missingLanguage: String?
    /// Read from disk when it is first needed.
    @ObservationIgnored private var isLoaded: Bool
    private var loaded: Transcript?

    init(_ media: FoundMedia, language: String?, place: UUID? = nil, addedAt: Date = .now) {
        id = UUID()
        self.place = place
        self.addedAt = addedAt
        kind = Self.kind(of: media.url)
        url = media.url
        bookmark = try? media.url.bookmarkData()
        folder = media.folder
        self.language = language
        state = .waiting
        duration = 0
        isLoaded = true
    }

    init(_ record: Record) {
        let url = URL(filePath: record.path)
        id = record.id
        self.url = url
        bookmark = record.bookmark
        folder = record.folder
        kind = Self.kind(of: url)
        addedAt = record.addedAt ?? (try? url.resourceValues(forKeys: [.addedToDirectoryDateKey]).addedToDirectoryDate) ?? .now
        place = record.place
        givenTitle = record.givenTitle
        sketch = record.sketch
        language = record.language
        state = record.state == .working ? .waiting : record.state
        duration = record.duration
        detectedLanguage = record.detectedLanguage
        missingLanguage = record.missingLanguage
        isLoaded = false
        findMovedFile()
    }

    var record: Record {
        Record(id: id, path: url.path, bookmark: bookmark, folder: folder, language: language, state: state,
               duration: duration, detectedLanguage: detectedLanguage, missingLanguage: missingLanguage,
               addedAt: addedAt, place: place, givenTitle: givenTitle, sketch: sketch)
    }

    private static func kind(of url: URL) -> Kind {
        url.path.hasPrefix(Folders.recordings.path + "/") ? .recording : MediaScanner.isVideo(url) ? .video : .audio
    }

    var name: String { url.lastPathComponent }
    /// The name the user gave it, or the file's own without what follows the dot.
    var title: String { givenTitle ?? url.deletingPathExtension().lastPathComponent }
    var exists: Bool { FileManager.default.fileExists(atPath: url.path) }
    private var file: URL { Folders.transcripts.appending(path: "\(id).json") }
    /// Only the text, for searching.
    var textFile: URL { Folders.transcripts.appending(path: "\(id).txt") }

    var transcript: Transcript? {
        get {
            if !isLoaded {
                isLoaded = true
                loaded = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Transcript.self, from: $0) }
            }
            return loaded
        }
        set {
            isLoaded = true
            loaded = newValue
        }
    }

    var isEdited: Bool { transcript?.segments.contains { $0.words.isEmpty } ?? false }

    func saveTranscript() throws {
        guard let transcript else { return }
        try FileManager.default.createDirectory(at: Folders.transcripts, withIntermediateDirectories: true)
        try JSONEncoder().encode(transcript).write(to: file, options: .atomic)
        summarize()
    }

    func deleteTranscript() {
        for file in [file, textFile] { try? FileManager.default.removeItem(at: file) }
    }

    /// Makes what the library shows and searches without opening the transcript.
    func summarize() {
        guard let transcript else { return }
        try? Data(transcript.segments.map(\.text).joined(separator: " ").utf8).write(to: textFile, options: .atomic)
        let levels = transcript.waveform ?? [], count = 60
        sketch = levels.count <= count ? levels : (0..<count).map { index in
            let part = levels[(index * levels.count / count)..<((index + 1) * levels.count / count)]
            return part.reduce(0, +) / Float(part.count)
        }
    }

    var isSummarized: Bool { sketch != nil && FileManager.default.fileExists(atPath: textFile.path) }

    /// A file that was renamed or moved is still found through its bookmark.
    func findMovedFile() {
        guard !exists, let bookmark else { return }
        var stale = false
        if let found = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
                                bookmarkDataIsStale: &stale) { url = found }
    }
}

/// The list of files and the queue that works through it.
@Observable final class Library {
    let preferences: Preferences
    let transcriber = Transcriber(files: Folders.models)
    private(set) var items: [MediaItem] = []
    private(set) var folders: [Folder] = []
    private(set) var isPaused = false
    /// Shown to the user once.
    var message: String?

    @ObservationIgnored private var jobs: [UUID: Task<Void, Never>] = [:]
    /// Goes before the rest of the queue: the file the user is looking at.
    @ObservationIgnored private var urgent: UUID?
    @ObservationIgnored private var activity: (any NSObjectProtocol)?
    private let index = Folders.support.appending(path: "library.json")

    init(preferences: Preferences) {
        self.preferences = preferences
        if let data = try? Data(contentsOf: index) {
            do {
                if let store = try? JSONDecoder().decode(Store.self, from: data) {
                    items = store.items.map(MediaItem.init)
                    folders = store.folders
                } else {
                    try openFirstFormat(data)
                }
            } catch {
                // Never write over a list that can't be read.
                try? FileManager.default.moveItem(at: index, to: Exporter.unused(index.appendingPathExtension("bak")) {
                    FileManager.default.fileExists(atPath: $0.path)
                })
                message = "Your previous library couldn’t be read. A copy of it was set aside."
            }
        }
        // Work left from last time goes on when the user says so.
        isPaused = items.contains { $0.state == .waiting }
        Task { await recoverRecordings() }
        Task {
            var isChanged = false
            for item in items where item.state == .done && !item.isSummarized {
                item.summarize()
                isChanged = true
                await Task.yield()
            }
            if isChanged { save() }
        }
    }

    private struct Store: Codable {
        var items: [MediaItem.Record]
        var folders: [Folder]
    }

    /// Version 0.1 kept only a list, in which every file named the folder it came from.
    private func openFirstFormat(_ data: Data) throws {
        items = try JSONDecoder().decode([MediaItem.Record].self, from: data).map(MediaItem.init)
        try? data.write(to: index.deletingLastPathComponent().appending(path: "library-0.1.json"), options: .withoutOverwriting)
        for item in items {
            if let name = item.folder?.split(separator: "/").first { item.place = folder(named: String(name)) }
        }
        save()
    }

    // MARK: Contents

    func item(_ id: UUID?) -> MediaItem? { id.flatMap { id in items.first { $0.id == id } } }
    var finished: [MediaItem] { items.filter { $0.state == .done } }
    var isWorking: Bool { items.contains { $0.state == .working } }
    var hasWaiting: Bool { items.contains { $0.state == .waiting } }

    /// Where new files are kept.
    enum Destination: Hashable {
        case none, folder(UUID), new(String)
        /// Each in a folder named after the one it was found in.
        case original
    }

    /// Adds files and starts on them.
    @discardableResult
    func add(_ media: [FoundMedia], language: String?, to destination: Destination) -> [MediaItem] {
        let now = Date.now
        let new = media.filter { !contains($0.url) }.map { media in
            let place: UUID? = switch destination {
            case .none: nil
            case .folder(let id): id
            case .new(let name): folder(named: name)
            case .original: (media.folder?.split(separator: "/").first).map { folder(named: String($0)) }
            }
            return MediaItem(media, language: language, place: place, addedAt: now)
        }
        items += new
        save()
        if !new.isEmpty { resume() }
        return new
    }

    func contains(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path
        return items.contains { $0.url.standardizedFileURL.path == path }
    }

    /// `withRecordings` also moves what Murmur itself recorded to the Trash.
    func remove(_ ids: Set<UUID>, withRecordings: Bool = false) {
        for item in items where ids.contains(item.id) {
            jobs[item.id]?.cancel()
            item.deleteTranscript()
            if withRecordings, item.kind == .recording { try? FileManager.default.trashItem(at: item.url, resultingItemURL: nil) }
        }
        items.removeAll { ids.contains($0.id) }
        save()
    }

    func rename(_ item: MediaItem, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        item.givenTitle = title.isEmpty ? nil : title
        save()
    }

    // MARK: Folders

    /// The folder with this name, made if there is none.
    @discardableResult
    func folder(named name: String) -> UUID {
        if let known = folders.first(where: { $0.name == name }) { return known.id }
        let new = Folder(name: name)
        folders.append(new)
        folders.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        save()
        return new.id
    }

    func renameFolder(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, let index = folders.firstIndex(where: { $0.id == id }) else { return }
        folders[index].name = name
        save()
    }

    /// What is in it stays in the library.
    func removeFolder(_ id: UUID) {
        for item in items where item.place == id { item.place = nil }
        folders.removeAll { $0.id == id }
        save()
    }

    func move(_ ids: Set<UUID>, to folder: UUID?) {
        for item in items where ids.contains(item.id) { item.place = folder }
        save()
    }

    func edit(_ item: MediaItem, segment: Int, text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var transcript = item.transcript, transcript.segments.indices.contains(segment),
              transcript.segments[segment].text != text else { return }
        if text.isEmpty {
            transcript.segments.remove(at: segment)
            for index in transcript.segments.indices { transcript.segments[index].id = index }
        } else {
            transcript.segments[segment].text = text
            transcript.segments[segment].words = []
        }
        item.transcript = transcript
        attempt { try item.saveTranscript() }
    }

    private func save() {
        attempt {
            try FileManager.default.createDirectory(at: Folders.support, withIntermediateDirectories: true)
            try JSONEncoder().encode(Store(items: items.map(\.record), folders: folders)).write(to: index, options: .atomic)
        }
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { message = error.localizedDescription }
    }

    // MARK: Queue

    func pause() { isPaused = true }

    func resume() {
        isPaused = false
        fill()
    }

    /// Does this file next.
    func hurry(_ item: MediaItem) {
        guard item.state == .waiting else { return }
        urgent = item.id
        fill()
    }

    /// Transcribes files again, in another language if one is given.
    func redo(_ items: [MediaItem], language: String??  = nil) {
        for item in items where jobs[item.id] == nil {
            if let language { item.language = language }
            item.findMovedFile()
            item.state = .waiting
            item.missingLanguage = nil
            item.progress = 0
        }
        save()
        resume()
    }

    /// Goes on with the files that were waiting for a language.
    func retry(with pack: LanguagePack) {
        let items = items.filter { item in item.missingLanguage.map(pack.languages.contains) ?? false }
        if !items.isEmpty { redo(items) }
    }

    /// Starts as many files as the power setting allows.
    func fill() {
        while !isPaused, jobs.count < preferences.power.files,
              let next = items.first(where: { $0.id == urgent && $0.state == .waiting }) ?? items.first(where: { $0.state == .waiting }) {
            next.state = .working
            jobs[next.id] = Task { await work(on: next) }
        }
        if jobs.isEmpty {
            if let activity { ProcessInfo.processInfo.endActivity(activity) }
            activity = nil
        } else if activity == nil {
            // Keeps the Mac awake, and macOS from slowing the app down in the background.
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiated, reason: "Transcribing")
        }
    }

    private func work(on item: MediaItem) async {
        let request = TranscriptionRequest(url: item.url, language: item.language, vocabulary: preferences.vocabulary)
        // A live recording already has a text; it stays until the better one is complete.
        let showsProgress = item.transcript == nil
        do {
            let result = try await transcriber.transcribe(request, threads: preferences.power.threads) { update in
                Task { @MainActor in
                    guard item.state == .working else { return }
                    item.progress = update.progress
                    item.duration = update.transcript.duration
                    item.detectedLanguage = update.transcript.language
                    if showsProgress { item.transcript = update.transcript }
                }
            }
            if items.contains(where: { $0.id == item.id }) {
                item.transcript = result
                item.duration = result.duration
                item.detectedLanguage = result.language
                item.state = .done
                attempt { try item.saveTranscript() }
                if preferences.autoExport { autoExport(item) }
            }
        } catch is CancellationError {
            // The item was removed.
        } catch {
            if case MurmurError.languageNotInstalled(let code) = error { item.missingLanguage = code }
            item.state = .failed(error.localizedDescription)
        }
        jobs[item.id] = nil
        save()
        fill()
    }

    // MARK: Export

    func sources(_ items: [MediaItem]) -> [ExportSource] {
        items.compactMap { item in
            item.transcript.map { transcript in
                let own = folders.first { $0.id == item.place }?.name
                let isWhereItWas = item.folder?.split(separator: "/").first.map(String.init) == own
                var file = item.url
                if let title = item.givenTitle?.replacing("/", with: "-").replacing(":", with: "-") {
                    file = file.deletingLastPathComponent().appending(path: "\(title).\(file.pathExtension)")
                }
                return ExportSource(file: file, folder: isWhereItWas ? item.folder : own?.replacing("/", with: "-"), transcript: transcript)
            }
        }
    }

    private func autoExport(_ item: MediaItem) {
        let plans = Exporter.plan(sources([item]), formats: preferences.sortedFormats, destination: preferences.exportFolder)
        attempt { try Exporter.write(plans, replace: false) }
    }

    func copy(_ items: [MediaItem], timed: Bool) {
        let sources = sources(items)
        let text = sources.count == 1
            ? (try? Exporter.render(sources[0], as: timed ? .timedText : .text)) ?? ""
            : Exporter.combined(sources, timed: timed)
        copyText(text)
    }

    func copyText(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: Recordings

    /// Adds a finished recording with the text that was written while it ran, then transcribes it more carefully.
    func addRecording(_ file: URL, transcript: Transcript, place: UUID?) -> MediaItem {
        let item = MediaItem(FoundMedia(url: file, folder: nil), language: transcript.language, place: place)
        item.transcript = transcript.segments.isEmpty ? nil : transcript
        item.duration = transcript.duration
        item.detectedLanguage = transcript.language
        items.append(item)
        attempt { try item.saveTranscript() }
        save()
        hurry(item)
        resume()
        return item
    }

    /// A .caf in the recordings folder is one the app could not finish, because it was closed or the Mac went off.
    private func recoverRecordings() async {
        let files = (try? FileManager.default.contentsOfDirectory(at: Folders.recordings, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "caf" {
            guard let recording = try? await Microphone.compress(file) else { continue }
            items.append(MediaItem(FoundMedia(url: recording, folder: nil), language: preferences.recordingLanguage))
            save()
            message = "A recording that was cut off last time has been recovered."
        }
    }
}
