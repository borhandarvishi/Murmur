import AppKit
import SwiftUI
import MurmurCore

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
    }

    let id: UUID
    private(set) var url: URL
    private let bookmark: Data?
    let folder: String?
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

    init(_ media: FoundMedia, language: String?) {
        id = UUID()
        url = media.url
        bookmark = try? media.url.bookmarkData()
        folder = media.folder
        self.language = language
        state = .waiting
        duration = 0
        isLoaded = true
    }

    init(_ record: Record) {
        id = record.id
        url = URL(filePath: record.path)
        bookmark = record.bookmark
        folder = record.folder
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
               duration: duration, detectedLanguage: detectedLanguage, missingLanguage: missingLanguage)
    }

    var name: String { url.lastPathComponent }
    /// The name without what follows the dot.
    var title: String { url.deletingPathExtension().lastPathComponent }
    var exists: Bool { FileManager.default.fileExists(atPath: url.path) }
    private var file: URL { Folders.transcripts.appending(path: "\(id).json") }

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
    }

    func deleteTranscript() { try? FileManager.default.removeItem(at: file) }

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
    var selection: Set<UUID> = []
    private(set) var isPaused = false
    private(set) var isScanning = false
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
                items = try JSONDecoder().decode([MediaItem.Record].self, from: data).map(MediaItem.init)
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
        if let first = items.first { selection = [first.id] }
        Task { await recoverRecordings() }
    }

    // MARK: Contents

    var selectedItems: [MediaItem] { items.filter { selection.contains($0.id) } }
    var finished: [MediaItem] { items.filter { $0.state == .done } }
    var isWorking: Bool { items.contains { $0.state == .working } }
    var hasWaiting: Bool { items.contains { $0.state == .waiting } }

    func add(_ urls: [URL]) {
        isScanning = true
        Task {
            let found = await Task.detached { MediaScanner.scan(urls) }.value
            isScanning = false
            guard !found.isEmpty else { return message = "There is no video or audio in there." }
            let known = Dictionary(items.map { ($0.url.standardizedFileURL.path, $0.id) }, uniquingKeysWith: { a, _ in a })
            let language = preferences.language == Preferences.automatic ? nil : preferences.language
            let new = found.filter { known[$0.url.standardizedFileURL.path] == nil }.map { MediaItem($0, language: language) }
            items += new
            if let first = new.first?.id ?? known[found[0].url.standardizedFileURL.path],
               selection.isEmpty || new.isEmpty || !isWorking { selection = [first] }
            save()
            if !new.isEmpty { resume() }
        }
    }

    func remove(_ ids: Set<UUID>) {
        for item in items where ids.contains(item.id) {
            jobs[item.id]?.cancel()
            item.deleteTranscript()
        }
        items.removeAll { ids.contains($0.id) }
        selection.subtract(ids)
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
            try JSONEncoder().encode(items.map(\.record)).write(to: index, options: .atomic)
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
            item.transcript.map { ExportSource(file: item.url, folder: item.folder, transcript: $0) }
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
    func addRecording(_ file: URL, transcript: Transcript) {
        let item = MediaItem(FoundMedia(url: file, folder: "Recordings"), language: transcript.language)
        item.transcript = transcript.segments.isEmpty ? nil : transcript
        item.duration = transcript.duration
        item.detectedLanguage = transcript.language
        items.insert(item, at: 0)
        selection = [item.id]
        attempt { try item.saveTranscript() }
        save()
        hurry(item)
        resume()
    }

    /// A .caf in the recordings folder is one the app could not finish, because it was closed or the Mac went off.
    private func recoverRecordings() async {
        let files = (try? FileManager.default.contentsOfDirectory(at: Folders.recordings, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "caf" {
            guard let recording = try? await Microphone.compress(file) else { continue }
            items.insert(MediaItem(FoundMedia(url: recording, folder: "Recordings"), language: preferences.recordingLanguage), at: 0)
            save()
            message = "A recording that was cut off last time has been recovered."
        }
    }
}
