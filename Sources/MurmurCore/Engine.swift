import CTinyASR
import Foundation

public let sampleRate = 16_000

/// A loaded language pack. Immutable after loading, so several files can use it at once.
public final class SpeechModel: @unchecked Sendable {
    let pointer: OpaquePointer
    public let languages: [String]

    /// `threads`: how many threads one file may use. Extra files running at the same time share them.
    public init(pack: URL, vad: URL, paragraphs: URL, threads: Int) throws {
        var error = [CChar](repeating: 0, count: 512)
        guard let pointer = tinyasr_load_file(pack.path, vad.path, &error, error.count) else {
            throw MurmurError.engine(Self.string(error))
        }
        self.pointer = pointer
        languages = (0..<tinyasr_lang_count(pointer)).compactMap { tinyasr_lang(pointer, $0).map { String(cString: $0) } }
        guard tinyasr_set_para_file(pointer, paragraphs.path, &error, error.count) == 1 else {
            throw MurmurError.engine(Self.string(error))
        }
        tinyasr_set_threads(pointer, UInt32(threads))
    }

    deinit { tinyasr_free(pointer) }

    static func string(_ buffer: [CChar]) -> String {
        String(decoding: buffer.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }
}

/// Recognition of one recording, fed in chunks. Use it from one thread at a time.
final class FileRecognizer {
    private let model: SpeechModel  // keeps the model alive
    private let pointer: OpaquePointer

    /// `vocabulary`: names and terms that should be preferred when the audio is close to them.
    init(model: SpeechModel, language: String, vocabulary: String) throws {
        var error = [CChar](repeating: 0, count: 512)
        guard let pointer = tinyasr_file_new(model.pointer, language, 0, &error, error.count) else {
            throw MurmurError.engine(SpeechModel.string(error))
        }
        self.model = model
        self.pointer = pointer
        if !vocabulary.isEmpty { tinyasr_file_set_context(pointer, vocabulary, nil, nil, 0) }
    }

    deinit { tinyasr_file_free(pointer) }

    func push(_ samples: [Float]) throws -> [Word] {
        tinyasr_file_push(pointer, samples, samples.count)
        return try drain()
    }

    func finish() throws -> [Word] {
        tinyasr_file_finish(pointer)
        return try drain()
    }

    private func drain() throws -> [Word] {
        var words: [Word] = []
        while let piece = tinyasr_file_next(pointer) {
            words += try JSONDecoder().decode([Word].self, from: Data(bytes: piece, count: strlen(piece)))
        }
        return words
    }
}

/// Tells which language is spoken.
public final class LanguageDetector: @unchecked Sendable {
    private let pointer: OpaquePointer

    public init(model: URL, vad: URL) throws {
        let modelData = try Data(contentsOf: model), vadData = try Data(contentsOf: vad)
        let loaded = modelData.withUnsafeBytes { tinylid_load($0.bindMemory(to: UInt8.self).baseAddress, $0.count) }
        guard let loaded else { throw MurmurError.engine("tinylid") }
        pointer = loaded
        let vadResult = vadData.withUnsafeBytes {
            tinylid_set_vad(loaded, $0.bindMemory(to: UInt8.self).baseAddress, $0.count)
        }
        guard vadResult == 0 else { throw MurmurError.engine("tinylid VAD") }
    }

    deinit { tinylid_free(pointer) }

    /// The likeliest of `candidates` (of every language, if empty) with its probability, or nil if nobody speaks.
    public func detect(_ samples: [Float], candidates: [String] = []) -> (language: String, probability: Float)? {
        var code = [CChar](repeating: 0, count: 32)
        var probability: Float = 0
        let found = tinylid_detect(
            pointer, samples, samples.count, candidates.joined(separator: ","), &code, code.count, &probability)
        return found == 1 ? (SpeechModel.string(code), probability) : nil
    }
}
