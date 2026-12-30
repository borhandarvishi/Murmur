import AVFoundation
import Foundation
import Testing
@testable import MurmurCore

private let package = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
private let files = ModelFiles(bundled: package.appending(path: "Models"),
                               downloaded: FileManager.default.temporaryDirectory.appending(path: "murmur-none"))
private let ffmpeg = FFmpegAudioStream.executable("ffmpeg")

/// Real speech, made by the system's voice, in several containers. The speech in "late.mp4" starts at 5 s.
private let fixtures: URL = {
    let folder = FileManager.default.temporaryDirectory.appending(path: "murmur-fixtures-2")
    let done = folder.appending(path: "done")
    if FileManager.default.fileExists(atPath: done.path) { return folder }
    try! FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    func run(_ tool: URL, _ arguments: [String]) {
        let process = Process()
        process.executableURL = tool
        process.arguments = arguments
        process.currentDirectoryURL = folder
        try! process.run()
        process.waitUntilExit()
        precondition(process.terminationStatus == 0, "\(tool.lastPathComponent) failed")
    }
    run(URL(filePath: "/usr/bin/say"), ["-v", "Samantha", "-o", "speech.aiff",
        "The quick brown fox jumps over the lazy dog. Today we will talk about the results of the last release."])
    run(URL(filePath: "/usr/bin/say"), ["-v", "Majed", "-o", "arabic.aiff", "مرحبا بكم جميعا في اجتماع اليوم. سنتحدث عن نتائج العمل في الشهر الماضي."])
    run(URL(filePath: "/usr/bin/afconvert"), ["-f", "m4af", "-d", "aac", "speech.aiff", "speech.m4a"])
    if let ffmpeg {
        let picture = ["-v", "error", "-y", "-f", "lavfi", "-i", "testsrc=size=640x360:rate=25"]
        run(ffmpeg, picture + ["-i", "speech.aiff", "-shortest", "-c:v", "h264_videotoolbox", "-c:a", "aac", "video.mp4"])
        run(ffmpeg, picture + ["-itsoffset", "5", "-i", "speech.aiff", "-t", "12", "-c:v", "h264_videotoolbox", "-c:a", "aac", "late.mp4"])
        run(ffmpeg, ["-v", "error", "-y", "-i", "video.mp4", "-c", "copy", "video.mkv"])
        run(ffmpeg, ["-v", "error", "-y", "-i", "late.mp4", "-c", "copy", "late.mkv"])
        run(ffmpeg, ["-v", "error", "-y", "-i", "speech.aiff", "-c:a", "libopus", "speech.opus"])
        run(ffmpeg, ["-v", "error", "-y", "-i", "video.mp4", "-an", "-c", "copy", "silent.mp4"])
        run(ffmpeg, ["-v", "error", "-y", "-i", "video.mkv", "-an", "-c", "copy", "silent.mkv"])
    }
    try! Data().write(to: done)
    return folder
}()

@Suite(.serialized) struct EngineTests {
    let transcriber = Transcriber(files: files)

    private func transcribe(_ name: String, language: String? = "en") async throws -> Transcript {
        try await transcriber.transcribe(TranscriptionRequest(url: fixtures.appending(path: name), language: language),
                                         threads: 2) { _ in }
    }

    @Test(arguments: ["speech.m4a", "speech.aiff", "video.mp4", "video.mkv", "speech.opus"])
    func readsEveryContainer(name: String) async throws {
        let transcript = try await transcribe(name)
        #expect(transcript.text.lowercased().contains("quick brown fox"))
        #expect(transcript.text.lowercased().contains("last release"))
        #expect(transcript.duration > 5 && transcript.duration < 9)
    }

    @Test(arguments: ["late.mp4", "late.mkv"])
    func timesFollowTheVideo(name: String) async throws {
        let first = try #require(try await transcribe(name).segments.first)
        #expect(abs(first.start - 5.1) < 0.5)
    }

    @Test(arguments: ["silent.mp4", "silent.mkv"])
    func saysWhenThereIsNoSound(name: String) async {
        await #expect(throws: MurmurError.noAudio) { try await transcribe(name) }
    }

    @Test func detectsTheLanguage() async throws {
        #expect(try await transcribe("speech.m4a", language: nil).language == "en")
    }

    /// The system's Arabic voice; Arabic is not among the bundled languages.
    @Test func namesALanguageThatIsMissing() async throws {
        await #expect(throws: MurmurError.languageNotInstalled("ar")) { try await transcribe("arabic.aiff", language: nil) }
    }

    @Test func reportsBadInput() async throws {
        await #expect(throws: MurmurError.missingFile) { try await transcribe("nothing.mp4") }
        await #expect(throws: MurmurError.languageNotInstalled("ko")) { try await transcribe("speech.m4a", language: "ko") }
        let junk = fixtures.appending(path: "junk.mp4")
        try Data("not a video".utf8).write(to: junk)
        await #expect(throws: MurmurError.self) { try await transcribe("junk.mp4") }
    }

    @Test func recognizesLiveSound() async throws {
        let live = try await transcriber.liveRecognizer(language: "en", vocabulary: "")
        let stream = try await openAudio(fixtures.appending(path: "speech.m4a"))
        while let samples = try stream.read() { _ = try live.push(samples) }
        try live.finish()
        #expect(live.transcript.text.lowercased().contains("quick brown fox"))
    }

    @Test func stopsWhenCancelled() async throws {
        let task = Task { try await transcribe("late.mp4") }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
    }
}

@Suite struct MicrophoneTests {
    /// Everything but the hardware: a microphone is swapped for another one in the middle of a recording.
    @Test func keepsRecordingAcrossMicrophones() async throws {
        final class Heard: @unchecked Sendable { var samples: [Float] = []; var level: Float = 0 }
        let heard = Heard()
        let folder = FileManager.default.temporaryDirectory.appending(path: "murmur-mic-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let microphone = Microphone { heard.samples += $0.samples; heard.level = max(heard.level, $0.level) }
        let file = folder.appending(path: "take.caf")
        try microphone.open(file)
        for (rate, channels) in [(44_100.0, 2), (16_000, 1)] as [(Double, AVAudioChannelCount)] {
            let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels)!
            #expect(microphone.use(format))
            for _ in 0..<20 {
                let frames = Int(rate / 10)
                let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))!
                buffer.frameLength = AVAudioFrameCount(frames)
                for channel in 0..<Int(channels) {
                    for frame in 0..<frames { buffer.floatChannelData![channel][frame] = 0.3 * sin(Float(frame) * 2 * .pi * 440 / Float(rate)) }
                }
                microphone.take(buffer, format: format)
            }
        }
        await microphone.stop()
        #expect(abs(heard.samples.count - 4 * sampleRate) < 800)
        #expect(heard.level > 0.5)

        let compressed = try await Microphone.compress(file)
        #expect(compressed.lastPathComponent == "take.m4a")
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(abs(try await AVURLAsset(url: compressed).load(.duration).seconds - 4) < 0.1)
    }
}
