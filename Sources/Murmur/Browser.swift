import Foundation
import Observation
import MurmurCore

/// What the window shows: a part of the library, or one project.
@Observable final class Browser {
    enum Filter: Hashable { case all, active, attention, folder(UUID) }
    enum Column { case name, length, added }

    /// Something that is being given a name.
    enum Naming: Equatable { case item(UUID), folder(UUID), newFolder(Set<UUID>) }

    var filter = Filter.all { didSet { if filter != oldValue { startOver() } } }
    var query = "" { didSet { if query != oldValue { startOver() } } }
    var column = Column.added
    var isAscending = false
    var page = 0 { didSet { if page != oldValue { (selection, hovered) = ([], nil) } } }
    var selection: Set<UUID> = []
    var hovered: UUID?
    /// The project on screen, and what was searched for when it was opened.
    private(set) var opened: UUID?
    private(set) var openedQuery = ""

    var naming: Naming?
    var deleting: Set<UUID> = []
    /// Where the texts contain the query.
    private(set) var excerpts: [UUID: String] = [:]

    private let library: Library
    private let preferences: Preferences

    init(library: Library) {
        self.library = library
        preferences = library.preferences
    }

    private func startOver() { (page, selection, hovered) = (0, [], nil) }

    // MARK: Contents

    func matches(_ item: MediaItem, _ filter: Filter) -> Bool {
        switch filter {
        case .all: true
        case .active: item.state == .working || item.state == .waiting
        case .attention: if case .failed = item.state { true } else { false }
        case .folder(let id): item.place == id
        }
    }

    func count(_ filter: Filter) -> Int { library.items.count { matches($0, filter) } }

    /// Everything that fits the filter and the search, in order.
    var items: [MediaItem] {
        let fitting = library.items.enumerated().filter { _, item in
            matches(item, filter) && (query.isEmpty || item.title.localizedStandardContains(query) || excerpts[item.id] != nil)
        }
        return fitting.sorted { a, b in
            let order: ComparisonResult = switch column {
            case .name: a.element.title.localizedStandardCompare(b.element.title)
            case .length: a.element.duration < b.element.duration ? .orderedAscending : a.element.duration > b.element.duration ? .orderedDescending : .orderedSame
            case .added: a.element.addedAt.compare(b.element.addedAt)
            }
            // Files added together stay in their own order.
            return order == .orderedSame ? a.offset < b.offset : (order == .orderedAscending) == isAscending
        }.map(\.element)
    }

    func paging(_ total: Int) -> Paging { Paging(total: total, size: preferences.pageSize, page: page) }

    func sort(by column: Column) {
        if self.column == column { isAscending.toggle() } else { (self.column, isAscending) = (column, column == .name) }
        page = 0
    }

    /// Looks for the query in every text.
    func search() async {
        let query = query
        guard !query.isEmpty else { return excerpts = [:] }
        try? await Task.sleep(for: .milliseconds(200))
        guard !Task.isCancelled else { return }
        let files = library.items.filter { $0.state == .done }.map { ($0.id, $0.textFile) }
        let found = await Task.detached {
            files.reduce(into: [UUID: String]()) { found, file in
                guard !Task.isCancelled, let text = try? String(contentsOf: file.1, encoding: .utf8) else { return }
                found[file.0] = TextSearch.excerpt(of: text, around: query)
            }
        }.value
        if !Task.isCancelled { excerpts = found }
    }

    // MARK: Going around

    func open(_ item: MediaItem) {
        openedQuery = excerpts[item.id] == nil ? "" : query
        opened = item.id
    }

    func close() { opened = nil }

    /// The project before or after the open one.
    func neighbor(_ step: Int) -> MediaItem? {
        let items = items
        guard let index = items.firstIndex(where: { $0.id == opened }), items.indices.contains(index + step) else { return nil }
        return items[index + step]
    }

    /// What a command such as Export is about.
    var chosen: Set<UUID> { opened.map { [$0] } ?? selection }

    func delete(_ ids: Set<UUID>, withRecordings: Bool) {
        if let opened, ids.contains(opened) { self.opened = nil }
        selection.subtract(ids)
        library.remove(ids, withRecordings: withRecordings)
    }

    func name(_ text: String) {
        switch naming {
        case .item(let id): if let item = library.item(id) { library.rename(item, to: text) }
        case .folder(let id): library.renameFolder(id, to: text)
        case .newFolder(let ids):
            let name = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { break }
            let folder = library.folder(named: name)
            if ids.isEmpty { filter = .folder(folder) } else { library.move(ids, to: folder) }
        case nil: break
        }
        naming = nil
    }
}

/// Files on their way in, before the user says go.
@Observable final class Intake {
    struct Staged: Identifiable {
        var media: FoundMedia
        var size: Int
        var isKnown: Bool
        var id: URL { media.url }
    }

    var isPresented = false
    private(set) var files: [Staged] = []
    /// Names of what is neither video nor audio.
    private(set) var rejected: [String] = []
    private(set) var isReading = false
    var destination = Library.Destination.none

    private let library: Library

    init(library: Library) { self.library = library }

    func present(in filter: Browser.Filter) {
        (files, rejected) = ([], [])
        if case .folder(let id) = filter { destination = .folder(id) } else { destination = .none }
        isPresented = true
    }

    var new: [Staged] { files.filter { !$0.isKnown } }
    /// The folders on disk the files came in.
    var origins: [String] {
        Set(files.compactMap { $0.media.folder?.split(separator: "/").first.map(String.init) }).sorted()
    }

    func add(_ urls: [URL]) {
        let urls = urls.filter(\.isFileURL)
        isReading = true
        Task {
            let (found, others) = await Task.detached {
                let found = MediaScanner.scan(urls).map { ($0, (try? $0.url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
                let others = urls.filter {
                    (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) != true && !MediaScanner.isMedia($0)
                }.map(\.lastPathComponent)
                return (found, others)
            }.value
            let known = Set(files.map(\.id))
            files += found.filter { !known.contains($0.0.url) }.map { Staged(media: $0.0, size: $0.1, isKnown: library.contains($0.0.url)) }
            rejected += others
            if destination == .none, !origins.isEmpty { destination = .original }
            isReading = false
        }
    }

    func remove(_ file: Staged) {
        files.removeAll { $0.id == file.id }
        if origins.isEmpty, destination == .original { destination = .none }
    }

    func start(language: String) -> [MediaItem] {
        isPresented = false
        return library.add(new.map(\.media), language: language == Preferences.automatic ? nil : language, to: destination)
    }
}
