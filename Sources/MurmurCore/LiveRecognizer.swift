import CTinyASR
import Foundation

/// Recognition of sound as it is spoken. Use it from one thread at a time.
public final class LiveRecognizer: @unchecked Sendable {
    private struct Event: Decodable {
        var type: String
        var words: [Word]?
        var open: [Word]?
        var tail: [Word]?
    }

    private let model: SpeechModel  // keeps the model alive
    private let pointer: OpaquePointer
    private let language: String
    private var segmenter = Segmenter()
    private var unfinished: [Word] = []
    private var samples = 0

    init(model: SpeechModel, language: String, vocabulary: String) throws {
        var error = [CChar](repeating: 0, count: 512)
        guard let pointer = tinyasr_session_new(model.pointer, language, nil, 0, 0, &error, error.count) else {
            throw MurmurError.engine(SpeechModel.string(error))
        }
        self.model = model
        self.pointer = pointer
        self.language = language
        if !vocabulary.isEmpty { tinyasr_session_set_context(pointer, vocabulary, nil, nil, 0) }
    }

    deinit { tinyasr_session_free(pointer) }

    /// Everything heard so far; its last words may still change.
    public var transcript: Transcript {
        var all = segmenter
        all.add(unfinished)
        return Transcript(language: language, duration: Double(samples) / Double(sampleRate), segments: all.segments)
    }

    /// 16 kHz mono samples. True if the transcript has changed.
    public func push(_ chunk: [Float]) throws -> Bool {
        samples += chunk.count
        return try apply(tinyasr_session_push(pointer, chunk, chunk.count))
    }

    public func finish() throws {
        _ = try apply(tinyasr_session_finish(pointer))
        unfinished = []
    }

    private func apply(_ json: UnsafePointer<CChar>?) throws -> Bool {
        guard let json else { return false }
        let events = try JSONDecoder().decode([Event].self, from: Data(bytes: json, count: strlen(json)))
        for event in events {
            switch event.type {
            case "commit": segmenter.add(event.words ?? [])
            case "partial": unfinished = (event.open ?? []) + (event.tail ?? [])
            case "replace":
                segmenter = Segmenter()
                segmenter.add(event.words ?? [])
            default: break
            }
        }
        return !events.isEmpty
    }
}
