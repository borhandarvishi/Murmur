import Foundation

public struct TranscriptionRequest: Sendable {
    public var url: URL
    /// nil: listen and choose among the installed languages.
    public var language: String?
    public var vocabulary: String

    public init(url: URL, language: String? = nil, vocabulary: String = "") {
        self.url = url
        self.language = language
        self.vocabulary = vocabulary
    }
}

public struct TranscriptionUpdate: Sendable {
    public var transcript: Transcript
    public var progress: Double
}

/// Turns media files into transcripts. Loads each model once and keeps it.
public actor Transcriber {
    private struct Key: Hashable { var pack: String; var threads: Int }

    private let files: ModelFiles
    private var models: [Key: SpeechModel] = [:]
    private var detector: LanguageDetector?

    public init(files: ModelFiles) { self.files = files }

    /// `threads`: for this file; 1 also moves the work to the quiet efficiency cores.
    public func transcribe(_ request: TranscriptionRequest, threads: Int,
                           update: @escaping @Sendable (TranscriptionUpdate) -> Void) async throws -> Transcript {
        nonisolated(unsafe) let stream = try await openAudio(request.url)
        defer { stream.close() }

        // With no language given, the opening is read ahead to hear which one it is.
        var opening: [Float] = []
        var language = request.language
        while language == nil {
            try Task.checkCancellation()
            let target = opening.count + sampleRate * 60
            while opening.count < target, let samples = try stream.read() { opening += samples }
            language = try detectLanguage(opening)
            // Nobody has spoken yet: listen further, but not forever.
            if language == nil, opening.count < target || opening.count >= sampleRate * 600 {
                language = files.installedLanguages.first
            }
        }
        let code = language!
        let model = try model(for: code, threads: threads)
        let head = opening
        let cancelled = Flag()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                // The model blocks its thread for long stretches, so it must not sit on Swift's shared pool.
                DispatchQueue(label: "murmur.file", qos: threads == 1 ? .utility : .userInitiated).async {
                    continuation.resume(with: Result {
                        try Self.recognize(stream, head: head, model: model, language: code,
                                           vocabulary: request.vocabulary, cancelled: cancelled, update: update)
                    })
                }
            }
        } onCancel: {
            cancelled.set()
        }
    }

    /// Recognition of live sound, such as a microphone.
    public func liveRecognizer(language: String, vocabulary: String) throws -> LiveRecognizer {
        try LiveRecognizer(model: model(for: language, threads: 2), language: language, vocabulary: vocabulary)
    }

    private func detectLanguage(_ samples: [Float]) throws -> String? {
        let installed = files.installedLanguages
        if detector == nil { detector = try LanguageDetector(model: files.detector, vad: files.vad) }
        guard let best = detector!.detect(samples, candidates: installed) else { return nil }
        // None of the installed languages fits, but another one clearly does: say so instead of writing nonsense.
        if best.probability < 0.15, let other = detector!.detect(samples), other.probability > 0.6,
           let missing = LanguageCatalog.language(closestTo: other.language), !installed.contains(missing) {
            throw MurmurError.languageNotInstalled(missing)
        }
        return best.language
    }

    private func model(for language: String, threads: Int) throws -> SpeechModel {
        guard let pack = LanguageCatalog.pack(for: language), let url = files.url(pack) else {
            throw MurmurError.languageNotInstalled(language)
        }
        let key = Key(pack: pack.id, threads: threads)
        if let model = models[key] { return model }
        let model = try SpeechModel(pack: url, vad: files.vad, paragraphs: files.paragraphs, threads: threads)
        models[key] = model
        return model
    }

    /// Frees a pack's memory, for one that was removed.
    public func unload(_ pack: LanguagePack) {
        models = models.filter { $0.key.pack != pack.id }
    }

    private static func recognize(_ stream: any AudioStream, head: [Float], model: SpeechModel, language: String,
                                  vocabulary: String, cancelled: Flag,
                                  update: @Sendable (TranscriptionUpdate) -> Void) throws -> Transcript {
        let recognizer = try FileRecognizer(model: model, language: language, vocabulary: vocabulary)
        var segmenter = Segmenter()
        var waveform = Waveform()
        var samples = 0
        var lastUpdate = Date.distantPast
        var chunk: [Float] = []

        func transcript() -> Transcript {
            let heard = Double(samples) / Double(sampleRate)
            return Transcript(language: language, duration: max(heard, stream.duration), segments: segmenter.segments,
                              waveform: waveform.levels)
        }
        func push() throws {
            if cancelled.isSet { throw CancellationError() }
            samples += chunk.count
            waveform.add(chunk)
            segmenter.add(try recognizer.push(chunk))
            chunk.removeAll(keepingCapacity: true)
            if lastUpdate.timeIntervalSinceNow < -0.2 {
                lastUpdate = .now
                let heard = Double(samples) / Double(sampleRate)
                update(TranscriptionUpdate(transcript: transcript(),
                                           progress: stream.duration > 0 ? min(heard / stream.duration, 1) : 0))
            }
        }

        // Pieces of 5 s: big enough to be efficient, small enough to show progress and stop quickly.
        let size = sampleRate * 5
        for start in Swift.stride(from: 0, to: head.count, by: size) {
            chunk = Array(head[start..<min(start + size, head.count)])
            try push()
        }
        while let more = try stream.read() {
            chunk += more
            if chunk.count >= size { try push() }
        }
        if !chunk.isEmpty { try push() }
        segmenter.add(try recognizer.finish())
        var result = transcript()
        result.duration = Double(samples) / Double(sampleRate)
        return result
    }
}

final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isSet: Bool { lock.withLock { value } }
    func set() { lock.withLock { value = true } }
}
