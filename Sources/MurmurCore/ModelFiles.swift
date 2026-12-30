import Compression
import CryptoKit
import Foundation

/// Where the model files are: the ones shipped in the app, and the ones the user downloaded.
public struct ModelFiles: Sendable {
    public let bundled: URL
    public let downloaded: URL

    public init(bundled: URL, downloaded: URL) {
        self.bundled = bundled
        self.downloaded = downloaded
    }

    public var vad: URL { bundled.appending(path: "silero_vad.onnx") }
    public var paragraphs: URL { bundled.appending(path: "tinypar.tpar") }
    public var detector: URL { bundled.appending(path: "tinylid.bin") }

    public func isBundled(_ pack: LanguagePack) -> Bool {
        FileManager.default.fileExists(atPath: bundled.appending(path: "\(pack.id).tzf").path)
    }

    public func url(_ pack: LanguagePack) -> URL? {
        [bundled, downloaded].map { $0.appending(path: "\(pack.id).tzf") }
            .first { FileManager.default.fileExists(atPath: $0.path) }
    }

    /// The languages that can be recognized now, in catalog order.
    public var installedLanguages: [String] {
        LanguageCatalog.packs.filter { url($0) != nil }.flatMap(\.languages)
    }

    public func remove(_ pack: LanguagePack) throws {
        try FileManager.default.removeItem(at: downloaded.appending(path: "\(pack.id).tzf"))
    }

    /// Checks a downloaded archive against the catalog and unpacks it. Nothing is left behind on failure.
    public func install(_ pack: LanguagePack, archive: URL) throws {
        let data = try Data(contentsOf: archive, options: .mappedIfSafe)
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard digest == pack.sha256 else { throw MurmurError.download("The file arrived damaged. Try again.") }
        try FileManager.default.createDirectory(at: downloaded, withIntermediateDirectories: true)
        try Self.gunzip(data).write(to: downloaded.appending(path: "\(pack.id).tzf"), options: .atomic)
    }

    static func gunzip(_ data: Data) throws -> Data {
        let damaged = MurmurError.download("The archive can’t be opened.")
        guard data.count > 18, data.starts(with: [0x1f, 0x8b, 8]) else { throw damaged }
        let flags = data[data.startIndex + 3]
        var body = data.dropFirst(10)
        if flags & 4 != 0 {  // extra field
            let bytes = [UInt8](body.prefix(2))
            body = body.dropFirst(2 + Int(bytes[0]) + Int(bytes[1]) << 8)
        }
        for flag: UInt8 in [8, 16] where flags & flag != 0 {  // name, comment
            guard let zero = body.firstIndex(of: 0) else { throw damaged }
            body = body[(zero + 1)...]
        }
        if flags & 2 != 0 { body = body.dropFirst(2) }

        var output = Data(), position = body.startIndex
        let filter = try InputFilter(.decompress, using: .zlib) { count -> Data? in
            let end = min(position + count, body.endIndex)
            defer { position = end }
            return position < end ? body[position..<end] : nil
        }
        while let piece = try filter.readData(ofLength: 1 << 20), !piece.isEmpty { output += piece }
        return output
    }
}

/// Downloads language packs, going on from where a dropped connection stopped.
public final class PackDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var jobs: [Int: (progress: @Sendable (Double) -> Void, done: CheckedContinuation<URL, any Error>)] = [:]
    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        return URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
    }()

    /// Downloads an archive to a temporary file, which the caller removes.
    public func download(_ url: URL, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        var resumeData: Data?
        var failures = 0
        while true {
            do {
                return try await attempt(url, resumeData: resumeData, progress: progress)
            } catch let error as URLError where error.code != .cancelled && failures < 8 {
                try Task.checkCancellation()
                resumeData = error.downloadTaskResumeData
                failures += 1
                try await Task.sleep(for: .seconds(min(failures * 2, 10)))
            } catch let error as URLError where error.code != .cancelled {
                throw MurmurError.download("Check your connection and try again.")
            }
        }
    }

    private func attempt(_ url: URL, resumeData: Data?, progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let task = resumeData.map { session.downloadTask(withResumeData: $0) } ?? session.downloadTask(with: url)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                lock.withLock { jobs[task.taskIdentifier] = (progress, continuation) }
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    private func finish(_ task: URLSessionTask, _ result: Result<URL, any Error>) {
        lock.withLock { jobs.removeValue(forKey: task.taskIdentifier) }?.done.resume(with: result)
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData _: Int64,
                           totalBytesWritten written: Int64, totalBytesExpectedToWrite total: Int64) {
        guard total > 0 else { return }
        lock.withLock { jobs[downloadTask.taskIdentifier] }?.progress(Double(written) / Double(total))
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                           didFinishDownloadingTo location: URL) {
        let code = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 200
        guard (200..<300).contains(code) else {
            return finish(downloadTask, .failure(MurmurError.download("The server answered \(code).")))
        }
        // The system deletes `location` as soon as this returns.
        let kept = FileManager.default.temporaryDirectory.appending(path: "murmur-\(UUID().uuidString).gz")
        finish(downloadTask, Result { try FileManager.default.moveItem(at: location, to: kept); return kept })
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        if let error { finish(task, .failure(error)) }
    }
}
