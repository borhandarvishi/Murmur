import AppKit
import Observation
import MurmurCore

/// Writes down what other apps on this Mac play, as they play it.
@Observable final class Listener {
    enum Phase { case idle, starting, listening }

    /// An app that is playing something.
    struct Source: Identifiable, Equatable {
        var id: String
        var name: String
        var icon: NSImage
    }

    private(set) var phase = Phase.idle
    private(set) var language = "en"
    private(set) var lines: [Lyrics.Line] = []
    /// When the text last changed, in seconds of listening.
    private(set) var changedAt = 0.0
    /// The last minute and a half, about ten a second.
    private(set) var sounds: [Recorder.Sound] = []
    private(set) var sources: [Source] = []
    /// An app plays, but macOS gives us silence.
    private(set) var isBlocked = false
    /// The window that asks how to listen.
    var isAsking = false
    var error: String?
    /// Whether the text is shown over other apps.
    var isFloating = false { didSet { if isFloating != oldValue { ribbon.isShown = isFloating && isRunning } } }
    @ObservationIgnored var onStart: () -> Void = {}

    private var since = Date.now
    @ObservationIgnored private var sound: SystemSound?
    @ObservationIgnored private var transcript: Transcript?
    /// What was heard before the language was changed.
    @ObservationIgnored private var earlier: [String] = []
    @ObservationIgnored private var emptyChunks = 0
    /// macOS has let us listen; silence is only silence from now on.
    @ObservationIgnored private var hasHeard = false
    /// Counts the starts, so that sound from before a restart is ignored.
    @ObservationIgnored private var run = 0
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private lazy var ribbon = Ribbon(listener: self)
    private let library: Library

    init(library: Library) { self.library = library }

    var isRunning: Bool { phase != .idle }

    func ask() {
        findSources()
        isAsking = true
    }

    func elapsed(at date: Date = .now) -> Double { max(date.timeIntervalSince(since), 0) }

    func start(language: String, floating: Bool) {
        guard phase == .idle else { return }
        onStart()
        (earlier, sounds, since) = ([], [], .now)
        begin(language)
        isFloating = floating
        watch = Task {
            while !Task.isCancelled {
                findSources()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func change(to language: String) {
        guard isRunning, language != self.language else { return }
        if let transcript { earlier.append(transcript.text) }
        begin(language)
    }

    /// Tries once more, after the user has been to System Settings.
    func retry() { if isBlocked { begin(language) } }

    private func begin(_ language: String) {
        run += 1
        let run = run
        sound?.stop()
        (sound, transcript, lines, isBlocked, emptyChunks) = (nil, nil, [], false, 0)
        (self.language, phase) = (language, .starting)
        Task {
            do {
                let live = try await library.transcriber.liveRecognizer(language: language, vocabulary: library.preferences.vocabulary)
                guard run == self.run else { return }
                let sound = SystemSound { [weak self] chunk in
                    let changed = (try? live.push(chunk.samples)) ?? false
                    let text = changed ? live.transcript : nil
                    Task { @MainActor in self?.show(text, chunk.level, isEmpty: chunk.isEmpty, run: run) }
                }
                try sound.start()
                self.sound = sound
                phase = .listening
            } catch {
                guard run == self.run else { return }
                stop()
                self.error = error.localizedDescription
            }
        }
    }

    private func show(_ text: Transcript?, _ level: Float, isEmpty: Bool, run: Int) {
        guard run == self.run, phase == .listening else { return }
        let now = elapsed()
        sounds.append(Recorder.Sound(id: (sounds.last?.id ?? 0) + 1, time: now, level: level))
        if sounds.count > 900 { sounds.removeFirst(100) }
        if !isEmpty { hasHeard = true }
        emptyChunks = isEmpty && !hasHeard && !sources.isEmpty ? emptyChunks + 1 : 0
        if isBlocked != (emptyChunks > 40) { isBlocked.toggle() }
        guard let text else { return }
        transcript = text
        let lines = Lyrics.lines(of: text.segments.suffix(9)).suffix(9)
        if Array(lines) != self.lines { (self.lines, changedAt) = (Array(lines), now) }
    }

    func stop() {
        run += 1
        sound?.stop()
        watch?.cancel()
        (sound, watch, phase, lines, isBlocked) = (nil, nil, .idle, [], false)
        isFloating = false
    }

    func copy() { library.copyText((earlier + [transcript?.text ?? ""]).filter { !$0.isEmpty }.joined(separator: "\n\n")) }

    /// Browsers play through helpers, which belong to the app whose name they begin with.
    private func findSources() {
        let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
        var found: [Source] = []
        for process in SystemSound.playing {
            let app = apps.first { $0.processIdentifier == process.pid }
                ?? apps.first { app in app.bundleIdentifier.map { !$0.isEmpty && process.bundleID.hasPrefix($0) } ?? false }
                ?? (process.bundleID.hasPrefix("com.apple.WebKit") ? apps.first { $0.bundleIdentifier == "com.apple.Safari" } : nil)
            guard let app, let id = app.bundleIdentifier, !found.contains(where: { $0.id == id }) else { continue }
            found.append(Source(id: id, name: app.localizedName ?? id, icon: app.icon ?? NSImage()))
        }
        if found.map(\.id) != sources.map(\.id) { sources = found }
    }
}
