import Foundation
import Observation
import MurmurCore

/// A running microphone recording with its live text.
@Observable final class Recorder {
    enum Phase { case idle, starting, recording, paused, saving }

    /// How loud it was at one moment of the recording, from 0 to 1.
    struct Sound: Identifiable {
        var id: Int
        var time: Double
        var level: Float
    }

    private(set) var phase = Phase.idle
    private(set) var language = "en"
    private(set) var title = ""
    private(set) var transcript: Transcript?
    /// The last minute and a half, about ten a second.
    private(set) var sounds: [Sound] = []
    /// The window that asks how to record.
    var isAsking = false
    var error: String?
    @ObservationIgnored var onFinish: (MediaItem) -> Void = { _ in }

    /// Recorded before the last pause, and when recording went on after it.
    private var before = 0.0
    private var since: Date?

    @ObservationIgnored private var microphone: Microphone?
    @ObservationIgnored private var recognizer: LiveRecognizer?
    @ObservationIgnored private var file: URL?
    @ObservationIgnored private var place: UUID?
    private let library: Library

    init(library: Library) { self.library = library }

    var isRunning: Bool { phase != .idle }

    func ask() { if phase == .idle { isAsking = true } }

    /// Seconds recorded, without the pauses.
    func elapsed(at date: Date = .now) -> Double { before + (since.map { max(date.timeIntervalSince($0), 0) } ?? 0) }

    static func defaultTitle(_ date: Date = .now) -> String {
        let style = Date.VerbatimFormatStyle(
            format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits)",
            timeZone: .current, calendar: Calendar(identifier: .gregorian))
        return "Recording \(date.formatted(style))"
    }

    func start(language: String, title: String, place: UUID?) {
        guard phase == .idle else { return }
        phase = .starting
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        (self.language, self.place) = (language, place)
        self.title = name.isEmpty ? Self.defaultTitle() : name
        (transcript, sounds, before, since) = (nil, [], 0, nil)
        Task {
            do {
                guard await Microphone.requestAccess() else {
                    phase = .idle
                    error = "Turn on the microphone for Murmur in System Settings › Privacy & Security › Microphone."
                    return
                }
                let live = try await library.transcriber.liveRecognizer(language: language, vocabulary: library.preferences.vocabulary)
                try FileManager.default.createDirectory(at: Folders.recordings, withIntermediateDirectories: true)
                let safe = self.title.replacing("/", with: "-").replacing(":", with: "-")
                let url = Exporter.unused(Folders.recordings.appending(path: "\(safe).caf")) {
                    FileManager.default.fileExists(atPath: $0.path)
                }
                let microphone = Microphone { [weak self] chunk in
                    let changed = (try? live.push(chunk.samples)) ?? false
                    let text = changed ? live.transcript : nil
                    Task { @MainActor in self?.show(text, level: chunk.level) }
                }
                try microphone.start(writingTo: url)
                (self.microphone, recognizer, file) = (microphone, live, url)
                since = .now
                phase = .recording
            } catch {
                phase = .idle
                self.error = error.localizedDescription
            }
        }
    }

    private func show(_ text: Transcript?, level: Float) {
        guard phase == .recording else { return }
        if let text { transcript = text }
        sounds.append(Sound(id: (sounds.last?.id ?? 0) + 1, time: elapsed(), level: level))
        if sounds.count > 900 { sounds.removeFirst(100) }
    }

    func togglePause() {
        if phase == .recording {
            microphone?.pause()
            (before, since) = (elapsed(), nil)
            phase = .paused
        } else if phase == .paused {
            do {
                try microphone?.resume()
                since = .now
                phase = .recording
            } catch { self.error = error.localizedDescription }
        }
    }

    func stop() async {
        guard phase == .recording || phase == .paused, let microphone, let recognizer, let file else { return }
        (before, since) = (elapsed(), nil)
        phase = .saving
        await microphone.stop()
        let result = await Task.detached {
            try? recognizer.finish()
            return recognizer.transcript
        }.value
        // If compressing fails, the original recording is still good.
        let final = (try? await Microphone.compress(file)) ?? file
        let item = library.addRecording(final, transcript: result, place: place)
        finish()
        onFinish(item)
    }

    /// Ends the recording and moves it to the Trash.
    func discard() async {
        guard phase == .recording || phase == .paused, let microphone, let file else { return }
        phase = .saving
        await microphone.stop()
        try? FileManager.default.trashItem(at: file, resultingItemURL: nil)
        finish()
    }

    private func finish() {
        (microphone, recognizer, file, place) = (nil, nil, nil, nil)
        phase = .idle
    }
}
