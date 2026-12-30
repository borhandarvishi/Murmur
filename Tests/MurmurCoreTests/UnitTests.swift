import Foundation
import Testing
@testable import MurmurCore

private func words(_ items: [(String, Double, Double)]) -> [Word] {
    items.map { Word(text: $0.0, start: $0.1, end: $0.2) }
}

private func source(_ path: String, folder: String? = nil) -> ExportSource {
    ExportSource(file: URL(filePath: path), folder: folder, transcript: Transcript(language: "fa", duration: 3661.5, segments: [
        Segment(id: 0, start: 1.25, end: 1.5, text: "سلام."),
        Segment(id: 1, start: 3661, end: 3661.5, text: "او گفت \"بله\"، <خب>"),
    ]))
}

private func temporaryFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "murmur-test-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url.resolvingSymlinksInPath()
}

@Suite struct SegmenterTests {
    @Test func cutsAtSentencesPausesAndBreaks() {
        var segmenter = Segmenter()
        segmenter.add(words([("سلام", 0, 0.4), ("خوبی؟", 0.5, 0.9), ("آره", 1, 1.2), ("خب", 3, 3.2)]))
        segmenter.add([Word(text: "\n", start: 3.2, end: 3.2, join: true), Word(text: "بعد", start: 3.3, end: 3.5)])
        #expect(segmenter.segments.map(\.text) == ["سلام خوبی؟", "آره", "خب", "بعد"])
        #expect(segmenter.segments.map(\.id) == [0, 1, 2, 3])
        #expect(segmenter.segments[0].end == 0.9)
    }

    @Test func longSpeechIsCutAfterAComma() {
        var segmenter = Segmenter()
        segmenter.add((0..<20).map { Word(text: $0 == 9 ? "نه،" : "کلمه", start: Double($0) * 0.5, end: Double($0) * 0.5 + 0.4) })
        #expect(segmenter.segments[0].words.count == 10)
        #expect(segmenter.segments.allSatisfy { $0.end - $0.start <= Segmenter.maxDuration })
        #expect(segmenter.segments.flatMap(\.words).count == 20)
    }

    @Test func joinedWordsTakeNoSpace() {
        var segmenter = Segmenter()
        segmenter.add([Word(text: "a", start: 0, end: 1), Word(text: "b", start: 1, end: 2, join: true)])
        #expect(segmenter.segments[0].text == "ab")
    }

    @Test func findsTheSegmentAtATime() {
        let transcript = source("/a.mp4").transcript
        #expect(transcript.segmentIndex(at: 0) == nil)
        #expect(transcript.segmentIndex(at: 1.25) == 0)
        #expect(transcript.segmentIndex(at: 100) == 0)
        #expect(transcript.segmentIndex(at: 9999) == 1)
    }
}

@Suite struct ExporterTests {
    @Test func formats() throws {
        let source = source("/v/a.mp4")
        #expect(try Exporter.render(source, as: .timedText).hasPrefix("[00:00:01] سلام.\n[01:01:01] "))
        let srt = try Exporter.render(source, as: .srt)
        // The first cue is stretched to one second.
        #expect(srt.hasPrefix("1\n00:00:01,250 --> 00:00:02,250\nسلام.\n\n2\n01:01:01,000 --> 01:01:02,000\n"))
        #expect(try Exporter.render(source, as: .vtt).contains("&lt;خب>"))
        #expect(try Exporter.render(source, as: .csv).contains("a.mp4,01:01:01.000,01:01:01.500,\"او گفت \"\"بله\"\"، <خب>\"\r\n"))
        let json = try JSONSerialization.jsonObject(with: Data(Exporter.render(source, as: .json).utf8)) as? [String: Any]
        #expect((json?["segments"] as? [Any])?.count == 2)
    }

    @Test func namesFollowTheMediaFile() {
        let sources = [source("/v/a.mp4", folder: "دوره/فصل ۱"), source("/v/a.mov", folder: "دوره/فصل ۱"), source("/w/a.mp4")]
        let beside = Exporter.plan(sources, formats: [.srt, .timedText], destination: nil).map(\.url.path)
        #expect(beside == ["/v/a.srt", "/v/a.timed.txt", "/v/a.mov.srt", "/v/a.mov.timed.txt", "/w/a.srt", "/w/a.timed.txt"])
        let elsewhere = Exporter.plan(sources, formats: [.srt], destination: URL(filePath: "/out")).map(\.url.path)
        #expect(elsewhere == ["/out/دوره/فصل ۱/a.srt", "/out/دوره/فصل ۱/a.mov.srt", "/out/a.srt"])
    }

    @Test func neverOverwritesUnlessAsked() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let own = folder.appending(path: "a.srt")
        try Data("mine".utf8).write(to: own)
        let plans = Exporter.plan([source(folder.appending(path: "a.mp4").path)], formats: [.srt], destination: nil)
        let written = try Exporter.write(plans, replace: false)
        #expect(written.map(\.lastPathComponent) == ["a 2.srt"])
        #expect(try String(contentsOf: own, encoding: .utf8) == "mine")
        try Exporter.write(plans, replace: true)
        #expect(try String(contentsOf: own, encoding: .utf8).hasPrefix("1\n"))
    }
}

@Suite struct ScannerTests {
    @Test func findsMediaInFoldersInFinderOrder() throws {
        let root = try temporaryFolder().appending(path: "دوره")
        defer { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: root.appending(path: "ب"), withIntermediateDirectories: true)
        for name in ["10.mp4", "2.mp4", "1.MKV", "note.txt", ".hidden.mp4", "list.m3u", "a.srt", "ب/3.opus"] {
            try Data().write(to: root.appending(path: name))
        }
        let found = MediaScanner.scan([root, root.appending(path: "2.mp4")])
        #expect(found.map(\.url.lastPathComponent) == ["1.MKV", "2.mp4", "10.mp4", "3.opus"])
        #expect(found.map(\.folder) == ["دوره", "دوره", "دوره", "دوره/ب"])
    }
}

@Suite struct CatalogTests {
    @Test func everyLanguageHasOnePackAndAName() {
        let codes = LanguageCatalog.packs.flatMap(\.languages)
        #expect(Set(codes).count == codes.count)
        for code in codes { #expect(LanguageCatalog.name(code) != code) }
    }

    @Test func gunzipHandlesNamedArchives() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let original = Data((0..<300_000).map { UInt8(truncatingIfNeeded: $0 &* 7 / 5) })
        let file = folder.appending(path: "x.bin")
        try original.write(to: file)
        let process = try Process.run(URL(filePath: "/usr/bin/gzip"), arguments: ["-N", file.path])
        process.waitUntilExit()
        #expect(try ModelFiles.gunzip(Data(contentsOf: folder.appending(path: "x.bin.gz"))) == original)
        #expect(throws: MurmurError.self) { try ModelFiles.gunzip(Data("<html>not a model at all</html>".utf8)) }
    }
}

@Suite struct ConfinedToolTests {
    private func run(_ tool: String, _ arguments: [String], file: URL) throws -> (status: Int32, output: String) {
        let process = confined(URL(filePath: tool), toReading: file, arguments: arguments), output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (process.terminationStatus, text)
    }

    @Test func readsOnlyItsFile() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let mine = folder.appending(path: "my file.txt"), other = folder.appending(path: "other.txt"), new = folder.appending(path: "new.txt")
        try Data("mine".utf8).write(to: mine)
        try Data("other".utf8).write(to: other)

        #expect(try run("/bin/cat", [mine.path], file: mine).output == "mine")
        #expect(try run("/bin/cat", [other.path], file: mine) == (1, ""))
        #expect(try run("/usr/bin/touch", [new.path], file: mine).status != 0)
        #expect(try run("/bin/sh", ["-c", "/bin/cat '\(mine.path)'"], file: mine).output.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: new.path))
    }

    @Test func cannotReachTheNetwork() throws {
        // To this Mac itself, where the refusal comes at once: 7 is "couldn't connect", which the rules cause as well,
        // so a listener shows the difference.
        let listener = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(listener) }
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var size = socklen_t(MemoryLayout<sockaddr_in>.size)
        let isReady = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(listener, $0, size) == 0 && listen(listener, 1) == 0 && getsockname(listener, $0, &size) == 0
            }
        }
        #expect(isReady)
        let port = String(UInt16(bigEndian: address.sin_port))
        let file = URL(filePath: "/dev/null")
        #expect(try run("/usr/bin/nc", ["-z", "127.0.0.1", port], file: file).status != 0)
        let free = try Process.run(URL(filePath: "/usr/bin/nc"), arguments: ["-z", "127.0.0.1", port])
        free.waitUntilExit()
        #expect(free.terminationStatus == 0)
    }
}

@Suite struct SilenceTests {
    @Test func skipsOnlyLongSilences() {
        let transcript = Transcript(language: "en", duration: 30, segments: [
            Segment(id: 0, start: 5, end: 7, text: "One."), Segment(id: 1, start: 8, end: 10, text: "Two."),
            Segment(id: 2, start: 20, end: 22, text: "Three."),
        ])
        #expect(transcript.speech(after: 0) == 4.7)
        #expect(transcript.speech(after: 6) == nil)
        #expect(transcript.speech(after: 7.5) == nil)
        #expect(transcript.speech(after: 10.1) == nil)
        #expect(transcript.speech(after: 11) == 19.7)
        #expect(transcript.speech(after: 25) == nil)
    }
}

@Suite struct PagingTests {
    @Test func offersOnlySizesThatMatter() {
        #expect(Paging.choices(for: 0) == [10])
        #expect(Paging.choices(for: 10) == [10])
        #expect(Paging.choices(for: 11) == [10, 20])
        #expect(Paging.choices(for: 51) == [10, 20, 50, 100])
        #expect(Paging(total: 15, size: 100, page: 0).size == 20)
        #expect(Paging(total: 500, size: 100, page: 0).size == 100)
    }

    @Test func staysInsideTheList() {
        #expect(Paging(total: 0, size: 10, page: 3).range == 0..<0)
        #expect(Paging(total: 10, size: 10, page: 1).page == 0)
        let last = Paging(total: 134, size: 10, page: 99)
        #expect(last.pages == 14 && last.page == 13 && last.range == 130..<134)
    }

    @Test func leavesGapsInLongLists() {
        #expect(Paging(total: 70, size: 10, page: 3).numbers == [0, 1, 2, 3, 4, 5, 6])
        #expect(Paging(total: 134, size: 10, page: 0).numbers == [0, 1, 2, 3, 4, nil, 13])
        #expect(Paging(total: 134, size: 10, page: 6).numbers == [0, nil, 5, 6, 7, nil, 13])
        #expect(Paging(total: 134, size: 10, page: 13).numbers == [0, nil, 9, 10, 11, 12, 13])
    }
}

@Suite struct TextSearchTests {
    private let text = "So tell me how the studio started. It was just the two of us, in a room above a bakery. We had one camera."

    @Test func showsWholeWordsAroundTheMatch() {
        #expect(TextSearch.excerpt(of: text, around: "BAKERY", reach: 14) == "… room above a bakery. We had one …")
        #expect(TextSearch.excerpt(of: text, around: "so tell", reach: 8) == "So tell me how …")
        #expect(TextSearch.excerpt(of: text, around: "kitchen") == nil)
        #expect(TextSearch.excerpt(of: text, around: "") == nil)
    }

    @Test func findsPersian() {
        #expect(TextSearch.excerpt(of: "نسخهٔ جدید سه‌شنبه منتشر شد", around: "سه‌شنبه") == "نسخهٔ جدید سه‌شنبه منتشر شد")
    }
}

@Suite struct LyricsTests {
    private func segment(_ id: Int, _ text: String) -> Segment {
        Segment(id: id, start: 0, end: 1, text: text, words: text.split(separator: " ").map { Word(text: String($0), start: 0, end: 1) })
    }

    @Test func cutsLinesBetweenWords() {
        let lines = Lyrics.lines(of: [segment(3, "There is the water on the rocks"), segment(4, "And now?")], limit: 14)
        #expect(lines.map(\.text) == ["There is the", "water on the", "rocks", "And now?"])
        #expect(lines.map(\.id) == [300, 301, 302, 400])
    }

    /// Else the text would jump while somebody speaks.
    @Test func earlierLinesStayWhenWordsArrive() {
        let before = Lyrics.lines(of: [segment(0, "People think the sea is one")], limit: 14)
        let after = Lyrics.lines(of: [segment(0, "People think the sea is one sound but")], limit: 14)
        #expect(Array(after.prefix(before.count - 1)) == Array(before.dropLast()))
    }

    @Test func keepsJoinedPartsTogether() {
        let words = [Word(text: "10", start: 0, end: 1), Word(text: "%", start: 1, end: 2, join: true), Word(text: "more", start: 2, end: 3)]
        #expect(Lyrics.lines(of: [Segment(id: 0, start: 0, end: 3, text: "10% more", words: words)]).first?.words == ["10%", "more"])
    }

    @Test func longWordGetsItsOwnLine() {
        #expect(Lyrics.lines(of: [segment(0, "a extraordinarily b")], limit: 5).map(\.text) == ["a", "extraordinarily", "b"])
        #expect(Lyrics.lines(of: [segment(0, "")]).isEmpty)
    }
}

@Suite struct SystemSoundTests {
    /// Recognizing takes up to a fifth of a second. The queue on which macOS hands over the sound must not wait for it, or sound is lost.
    @Test func slowWorkDoesNotHoldUpTheSound() {
        let done = DispatchSemaphore(value: 0)
        let sound = SystemSound(pulse: Pulse()) { _ in
            usleep(200_000)
            done.signal()
        }
        let start = ContinuousClock.now
        for _ in 0..<3 { sound.take([Float](repeating: 0.1, count: 1600)) }
        #expect(ContinuousClock.now - start < .milliseconds(100))
        for _ in 0..<3 { done.wait() }
    }
}

@Suite struct BeatTrackerTests {
    /// Short thumps with a little noise, as the drum of a song.
    private func drum(beatsPerMinute: Double, seconds: Double) -> [Float] {
        var random = SystemRandomNumberGenerator()
        return (0..<Int(seconds * 16_000)).map { index in
            let age = (Double(index) / 16_000).truncatingRemainder(dividingBy: 60 / beatsPerMinute)
            return Float(sin(2 * .pi * 60 * age) * exp(-age * 14)) * 0.6 + .random(in: -0.02...0.02, using: &random)
        }
    }

    private func beats(in sound: [Float]) -> (times: [Double], told: [Double], tracker: BeatTracker) {
        var tracker = BeatTracker(), times: [Double] = [], told: [Double] = []
        for start in stride(from: 0, to: sound.count - 170, by: 170) {
            for beat in tracker.push(Array(sound[start..<start + 170])) {
                times.append(beat)
                told.append(tracker.heard)
            }
        }
        return (times, told, tracker)
    }

    @Test(arguments: [80.0, 100, 128]) func findsTheBeatBeforeItComes(beatsPerMinute: Double) throws {
        let spacing = 60 / beatsPerMinute, found = beats(in: drum(beatsPerMinute: beatsPerMinute, seconds: 15))
        #expect(abs(try #require(found.tracker.period) - spacing) < 0.015)
        #expect(found.times.count > 12)
        for (time, told) in zip(found.times, found.told).dropFirst(3) {
            #expect(told < time)
            #expect(abs(time / spacing - (time / spacing).rounded()) * spacing < 0.04)
        }
    }

    @Test func noiseAndSilenceHaveNoBeat() {
        var random = SystemRandomNumberGenerator()
        #expect(beats(in: (0..<160_000).map { _ in .random(in: -0.3...0.3, using: &random) }).times.isEmpty)
        #expect(beats(in: [Float](repeating: 0, count: 160_000)).times.isEmpty)
    }
}
