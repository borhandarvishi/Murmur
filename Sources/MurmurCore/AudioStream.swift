import AVFoundation
import Foundation

/// The sound of a media file as 16 kHz mono samples. The picture is never decoded.
protocol AudioStream: AnyObject {
    /// Seconds; 0 if unknown.
    var duration: Double { get }
    /// The next samples, or nil at the end.
    func read() throws -> [Float]?
    func close()
}

func openAudio(_ url: URL) async throws -> any AudioStream {
    guard FileManager.default.fileExists(atPath: url.path) else { throw MurmurError.missingFile }
    if let stream = try await SystemAudioStream.open(url) { return stream }
    guard let ffmpeg = FFmpegAudioStream.executable("ffmpeg") else { throw MurmurError.needsFFmpeg }
    return try FFmpegAudioStream(url, ffmpeg: ffmpeg)
}

/// Reads with AVFoundation, which hands over only the audio track of a video.
final class SystemAudioStream: AudioStream {
    let duration: Double
    private let reader: AVAssetReader
    private let output: AVAssetReaderTrackOutput
    private var position = 0  // samples handed out
    private var pending: [Float]?

    /// nil if macOS can't read this kind of file.
    static func open(_ url: URL) async throws -> SystemAudioStream? {
        let asset = AVURLAsset(url: url)
        guard let (tracks, duration, readable) = try? await asset.load(.tracks, .duration, .isReadable), readable
        else { return nil }
        let audio = tracks.filter { $0.mediaType == .audio }
        guard !audio.isEmpty else {
            if tracks.isEmpty { return nil }
            throw MurmurError.noAudio
        }
        var track = audio[0]
        for candidate in audio where (try? await candidate.load(.isEnabled)) == true {
            track = candidate
            break
        }
        guard let reader = try? AVAssetReader(asset: asset) else { return nil }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return nil }
        reader.add(output)
        guard reader.startReading() else { return nil }
        return SystemAudioStream(reader, output, duration: duration.seconds.isFinite ? duration.seconds : 0)
    }

    private init(_ reader: AVAssetReader, _ output: AVAssetReaderTrackOutput, duration: Double) {
        self.reader = reader
        self.output = output
        self.duration = duration
    }

    func read() throws -> [Float]? {
        if let samples = pending {
            pending = nil
            position += samples.count
            return samples
        }
        while let buffer = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let count = CMBlockBufferGetDataLength(block) / MemoryLayout<Float>.size
            guard count > 0 else { continue }
            var samples = [Float](repeating: 0, count: count)
            let status = samples.withUnsafeMutableBytes {
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: $0.count, destination: $0.baseAddress!)
            }
            guard status == kCMBlockBufferNoErr else { throw MurmurError.unsupported("(\(status))") }
            // Sound that starts late or has a hole must not pull the following times forward.
            let time = CMSampleBufferGetOutputPresentationTimeStamp(buffer).seconds
            let gap = time.isFinite ? Int(time * Double(sampleRate)) - position : 0
            if gap > sampleRate / 10 {
                pending = samples
                return silence(gap)
            }
            position += count
            return samples
        }
        if reader.status == .failed {
            throw MurmurError.unsupported(reader.error?.localizedDescription ?? "")
        }
        return nil
    }

    private func silence(_ gap: Int) -> [Float] {
        position += gap
        return [Float](repeating: 0, count: gap)
    }

    func close() { reader.cancelReading() }
}

/// Reads what macOS can't (mkv, webm, avi, …) with ffmpeg, if there is one.
final class FFmpegAudioStream: AudioStream {
    let duration: Double
    private let process: Process
    private let output = Pipe()
    private let log: URL
    private var rest = Data()

    static func executable(_ name: String) -> URL? {
        let folders = [Bundle.main.bundleURL.appending(path: "Contents/Helpers").path,
                       "/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin"]
        return folders.map { URL(filePath: $0).appending(path: name) }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    init(_ url: URL, ffmpeg: URL) throws {
        duration = Self.probe(url)
        log = FileManager.default.temporaryDirectory.appending(path: "murmur-\(UUID().uuidString).log")
        FileManager.default.createFile(atPath: log.path, contents: nil)
        process = confined(ffmpeg, toReading: url, arguments: [
            "-nostdin", "-v", "error", "-protocol_whitelist", "file,pipe", "-i", "file:\(url.path)",
            "-map", "0:a:0", "-vn", "-sn", "-dn", "-af", "aresample=\(sampleRate):async=1:first_pts=0",
            "-ac", "1", "-f", "f32le", "-",
        ])
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = try FileHandle(forWritingTo: log)
        try process.run()
    }

    deinit { close() }

    func read() throws -> [Float]? {
        while let data = try output.fileHandleForReading.read(upToCount: 1 << 18), !data.isEmpty {
            rest += data
            let count = rest.count / 4
            guard count > 0 else { continue }
            var samples = [Float](repeating: 0, count: count)
            _ = samples.withUnsafeMutableBytes { rest.copyBytes(to: $0, count: count * 4) }
            rest = Data(rest.dropFirst(count * 4))
            return samples
        }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let detail = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
            if detail.contains("matches no streams") { throw MurmurError.noAudio }
            throw MurmurError.unsupported(String(detail.split(separator: "\n").last ?? "").replacing(#/file:\/.*?: /#, with: ""))
        }
        return nil
    }

    func close() {
        if process.isRunning { process.terminate() }
        try? FileManager.default.removeItem(at: log)
    }

    private static func probe(_ url: URL) -> Double {
        guard let ffprobe = executable("ffprobe") else { return 0 }
        let output = Pipe()
        let process = confined(ffprobe, toReading: url, arguments: [
            "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", "file:\(url.path)",
        ])
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return 0 }
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        return Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
    }
}

/// A tool that can read one file, and otherwise neither the user's files nor the network, and that can't write or start
/// anything. A media file made to attack the tool then has nothing to gain.
func confined(_ tool: URL, toReading file: URL, arguments: [String]) -> Process {
    func real(_ url: URL) -> String {
        guard let path = realpath(url.path, nil) else { return url.path }
        defer { free(path) }
        return String(cString: path)
    }
    let rules = """
        (version 1)
        (allow default)
        (deny network*)
        (deny file-write* (require-not (literal "/dev/null")))
        (deny file-read-data (subpath "/Users") (subpath "/Volumes") (subpath "/private/var/folders"))
        (allow file-read-data (literal (param "FILE")) (literal (param "TOOL")))
        (deny process-fork)
        (deny process-exec*)
        (allow process-exec* (literal (param "TOOL")))
        """
    let process = Process()
    process.executableURL = URL(filePath: "/usr/bin/sandbox-exec")
    process.arguments = ["-D", "FILE=\(real(file))", "-D", "TOOL=\(real(tool))", "-p", rules, real(tool)] + arguments
    return process
}
