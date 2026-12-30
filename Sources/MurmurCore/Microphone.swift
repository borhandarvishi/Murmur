import AVFoundation
import Foundation

/// Records the microphone to a file and hands out the same sound as 16 kHz mono samples.
public final class Microphone: @unchecked Sendable {
    public struct Chunk: Sendable {
        public var samples: [Float]
        /// Loudness from 0 to 1.
        public var level: Float
    }

    /// Everything is written in this format, whichever microphone is in use.
    private static let fileFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48_000, channels: 1, interleaved: false)!
    static let speechFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: Double(sampleRate), channels: 1, interleaved: false)!

    private let engine = AVAudioEngine()
    private let queue = DispatchQueue(label: "murmur.microphone", qos: .userInitiated)
    private let onChunk: @Sendable (Chunk) -> Void
    private var file: AVAudioFile?
    private var toFile: AVAudioConverter?
    private let toSpeech = AVAudioConverter(from: Microphone.fileFormat, to: Microphone.speechFormat)!
    private var isPaused = false
    private var observer: (any NSObjectProtocol)?

    /// `onChunk` runs on a background queue, about ten times a second.
    public init(onChunk: @escaping @Sendable (Chunk) -> Void) { self.onChunk = onChunk }

    public static func requestAccess() async -> Bool { await AVCaptureDevice.requestAccess(for: .audio) }

    /// The file should end in .caf: such a file stays readable even if the app dies while writing it.
    public func start(writingTo url: URL) throws {
        try open(url)
        try listen()
        // Plugging in headphones stops the engine; go on with whatever microphone there is now.
        observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            queue.async { if !self.isPaused { try? self.listen() } }
        }
    }

    /// Lets go of the microphone until `resume`. The recording goes on in the same file.
    public func pause() {
        queue.sync {
            isPaused = true
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
    }

    public func resume() throws {
        try queue.sync {
            isPaused = false
            try listen()
        }
    }

    /// What macOS calls the microphone in use.
    public static var name: String? { AVCaptureDevice.default(for: .audio)?.localizedName }

    func open(_ url: URL) throws {
        file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: Self.fileFormat.sampleRate,
            AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
        ], commonFormat: .pcmFormatFloat32, interleaved: false)
    }

    private func listen() throws {
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              use(format) else { throw MurmurError.noMicrophone }
        input.installTap(onBus: 0, bufferSize: 4800, format: format) { [weak self] buffer, _ in
            nonisolated(unsafe) let buffer = buffer
            guard let self else { return }
            queue.async { self.take(buffer, format: format) }
        }
        engine.prepare()
        try engine.start()
    }

    /// Prepares for buffers in the format of the current microphone.
    func use(_ format: AVAudioFormat) -> Bool {
        toFile = AVAudioConverter(from: format, to: Self.fileFormat)
        toFile?.downmix = true
        return toFile != nil
    }

    func take(_ buffer: AVAudioPCMBuffer, format: AVAudioFormat) {
        guard let toFile, toFile.inputFormat == format,  // else it is left over from the previous microphone
              let sound = Self.convert(buffer, with: toFile) else { return }
        try? file?.write(from: sound)
        guard let speech = Self.convert(sound, with: toSpeech), speech.frameLength > 0 else { return }
        let samples = Array(UnsafeBufferPointer(start: speech.floatChannelData![0], count: Int(speech.frameLength)))
        onChunk(Chunk(samples: samples, level: Self.level(samples)))
    }

    /// Loudness from 0 to 1.
    static func level(_ samples: [Float]) -> Float {
        let power = samples.reduce(0) { $0 + $1 * $1 } / Float(max(samples.count, 1))
        let decibels = 10 * log10(max(power, 1e-9))
        return min(max((decibels + 55) / 45, 0), 1)
    }

    static func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter) -> AVAudioPCMBuffer? {
        let ratio = converter.outputFormat.sampleRate / converter.inputFormat.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: converter.outputFormat, frameCapacity: capacity) else { return nil }
        nonisolated(unsafe) var next: AVAudioPCMBuffer? = buffer
        let status = converter.convert(to: output, error: nil) { _, state in
            defer { next = nil }
            state.pointee = next == nil ? .noDataNow : .haveData
            return next
        }
        return status == .error ? nil : output
    }

    /// Returns once every chunk has been handed out and the file is complete.
    public func stop() async {
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        await withCheckedContinuation { done in
            queue.async {
                self.file = nil  // closes it
                done.resume()
            }
        }
    }

    /// Turns a finished recording into a small .m4a beside it and removes the original.
    public static func compress(_ recording: URL) async throws -> URL {
        let target = Exporter.unused(recording.deletingPathExtension().appendingPathExtension("m4a")) {
            FileManager.default.fileExists(atPath: $0.path)
        }
        guard let session = AVAssetExportSession(asset: AVURLAsset(url: recording), presetName: AVAssetExportPresetAppleM4A)
        else { throw MurmurError.unsupported("") }
        try await session.export(to: target, as: .m4a)
        try FileManager.default.removeItem(at: recording)
        return target
    }
}
