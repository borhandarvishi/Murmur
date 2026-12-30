import Foundation
import Observation
import MurmurCore

/// A running microphone recording with its live text.
@Observable final class Recorder {
    enum Phase { case idle, starting, recording, saving }

    /// How loud it was at one moment, from 0 to 1.
    struct Sound: Identifiable {
        var id: Int
        var time: Date
        var level: Float
    }

    private(set) var phase = Phase.idle
    private(set) var transcript: Transcript?
    /// The last minute and a half, about ten a second.
    private(set) var sounds: [Sound] = []
    private(set) var startedAt = Date.now
    var error: String?

    @ObservationIgnored private var microphone: Microphone?
    @ObservationIgnored private var recognizer: LiveRecognizer?
    @ObservationIgnored private var file: URL?
    private let library: Library

    init(library: Library) { self.library = library }

    func start() {
        guard phase == .idle else { return }
        phase = .starting
        transcript = nil
        sounds = []
        let preferences = library.preferences
        Task {
            do {
                guard await Microphone.requestAccess() else {
                    phase = .idle
                    error = "Murmur may not use the microphone. Turn it on in System Settings › Privacy & Security › Microphone."
                    return
                }
                let live = try await library.transcriber.liveRecognizer(
                    language: preferences.recordingLanguage, vocabulary: preferences.vocabulary)
                try FileManager.default.createDirectory(at: Folders.recordings, withIntermediateDirectories: true)
                let name = "Recording \(Date.now.formatted(Date.VerbatimFormatStyle(format: "\(year: .defaultDigits)-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)).\(minute: .twoDigits).\(second: .twoDigits)", timeZone: .current, calendar: Calendar(identifier: .gregorian)))).caf"
                let url = Folders.recordings.appending(path: name)
                let microphone = Microphone { [weak self] chunk in
                    let changed = (try? live.push(chunk.samples)) ?? false
                    let text = changed ? live.transcript : nil
                    Task { @MainActor in self?.show(text, level: chunk.level) }
                }
                try microphone.start(writingTo: url)
                (self.microphone, recognizer, file) = (microphone, live, url)
                startedAt = .now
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
        sounds.append(Sound(id: (sounds.last?.id ?? 0) + 1, time: .now, level: level))
        if sounds.count > 900 { sounds.removeFirst(100) }
    }

    func stop() async {
        guard phase == .recording, let microphone, let recognizer, let file else { return }
        phase = .saving
        await microphone.stop()
        let result = await Task.detached {
            try? recognizer.finish()
            return recognizer.transcript
        }.value
        // If compressing fails, the original recording is still good.
        let final = (try? await Microphone.compress(file)) ?? file
        library.addRecording(final, transcript: result)
        (self.microphone, self.recognizer, self.file) = (nil, nil, nil)
        phase = .idle
    }
}
