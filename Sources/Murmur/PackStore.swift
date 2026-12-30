import Foundation
import Observation
import MurmurCore

/// The language packs: which are here, and downloading the others.
@Observable final class PackStore {
    enum Status: Equatable { case bundled, installed, downloading(Double), failed(String), available }

    private(set) var statuses: [String: Status] = [:]
    @ObservationIgnored private var tasks: [String: Task<Void, Never>] = [:]
    private let files = Folders.models
    private let downloader = PackDownloader()
    private let transcriber: Transcriber
    @ObservationIgnored var onInstall: (LanguagePack) -> Void = { _ in }

    init(transcriber: Transcriber) {
        self.transcriber = transcriber
        for pack in LanguageCatalog.packs { statuses[pack.id] = current(pack) }
    }

    /// Codes that can be recognized now.
    var languages: [String] {
        LanguageCatalog.packs.filter { [.bundled, .installed].contains(statuses[$0.id]) }.flatMap(\.languages)
    }

    private func current(_ pack: LanguagePack) -> Status {
        files.isBundled(pack) ? .bundled : files.url(pack) != nil ? .installed : .available
    }

    func download(_ pack: LanguagePack) {
        guard tasks[pack.id] == nil else { return }
        statuses[pack.id] = .downloading(0)
        tasks[pack.id] = Task {
            do {
                let archive = try await downloader.download(pack.url) { progress in
                    Task { @MainActor in
                        if case .downloading = self.statuses[pack.id] { self.statuses[pack.id] = .downloading(progress) }
                    }
                }
                defer { try? FileManager.default.removeItem(at: archive) }
                try await Task.detached { [files] in try files.install(pack, archive: archive) }.value
                statuses[pack.id] = .installed
                onInstall(pack)
            } catch {
                statuses[pack.id] = Task.isCancelled ? .available : .failed(error.localizedDescription)
            }
            tasks[pack.id] = nil
        }
    }

    func cancel(_ pack: LanguagePack) { tasks[pack.id]?.cancel() }

    func remove(_ pack: LanguagePack) {
        do {
            try files.remove(pack)
            statuses[pack.id] = .available
            Task { await transcriber.unload(pack) }
        } catch {
            statuses[pack.id] = .failed(error.localizedDescription)
        }
    }
}
