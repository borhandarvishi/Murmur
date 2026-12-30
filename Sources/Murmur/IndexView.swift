import SwiftUI
import MurmurCore

/// The files, like the index of a book.
struct IndexView: View {
    @Environment(Library.self) private var library
    @Environment(Recorder.self) private var recorder
    @Environment(PackStore.self) private var packs
    @Environment(ExportRequest.self) private var exports
    @Environment(\.chooseMedia) private var chooseMedia
    @State private var search = ""
    @State private var removing: Set<UUID> = []
    /// Where a Shift-click range starts, and where the arrow keys are.
    @State private var anchor: UUID?
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 18) {
                Button("Add files") { chooseMedia() }.help("Videos, audio or whole folders")
                Menu {
                    ForEach(packs.languages, id: \.self) { code in
                        Button("Record in \(LanguageCatalog.name(code))") {
                            library.preferences.recordingLanguage = code
                            recorder.start()
                        }
                    }
                } label: {
                    Text("Record")
                } primaryAction: {
                    recorder.start()
                }
                .menuStyle(.button).menuIndicator(.hidden).fixedSize()
                .help("Record in \(LanguageCatalog.name(library.preferences.recordingLanguage)). Hold for other languages.")
                Spacer(minLength: 0)
                SettingsLink { Text("Settings") }
            }
            .buttonStyle(WordButton())
            .padding(.bottom, 8)
            Rectangle().fill(Color.hairline).frame(height: 1)
            if library.items.count > 8 {
                SearchField(text: $search, prompt: "Find a file").padding(.top, 8)
            }
            list
            QueueLine().padding(.bottom, 20)
        }
        .confirmationDialog("Remove \(files(removing.count)) and the transcripts?", isPresented: Binding { !removing.isEmpty } set: { if !$0 { removing = [] } }) {
            Button("Remove", role: .destructive) { library.remove(removing) }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The videos and audio files themselves stay where they are.")
        }
    }

    private var list: some View {
        ScrollViewReader { scroller in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(sections, id: \.folder) { section in
                        if let folder = section.folder {
                            Text(folder.replacing("/", with: " › "))
                                .font(.ui(13))
                                .foregroundStyle(Color.inkFaint)
                                .lineLimit(1).truncationMode(.head)
                                .padding(.top, 14).padding(.bottom, 2)
                        }
                        ForEach(section.items) { item in
                            IndexRow(item: item, isSelected: library.selection.contains(item.id))
                                .id(item.id)
                                .onTapGesture { click(item) }
                                .contextMenu { menu(for: item) }
                                .accessibilityAddTraits(library.selection.contains(item.id) ? [.isButton, .isSelected] : .isButton)
                        }
                    }
                }
                .padding(.leading, 18)  // room for the comma beside a selected file
                .padding(.vertical, 6)
            }
            .padding(.leading, -18)
            .scrollIndicators(.never)
            .focusable()
            .focusEffectDisabled()
            .focused($isFocused)
            .onMoveCommand { direction in
                if let id = move(direction) { scroller.scrollTo(id) }
            }
            .onDeleteCommand { remove(library.selection) }
            .onKeyPress("a", phases: .down) { press in
                guard press.modifiers == .command else { return .ignored }
                library.selection = Set(visible.map(\.id))
                return .handled
            }
        }
    }

    // MARK: Contents

    private var visible: [MediaItem] { sections.flatMap(\.items) }

    private var sections: [(folder: String?, items: [MediaItem])] {
        let items = search.isEmpty ? library.items : library.items.filter { $0.name.localizedStandardContains(search) }
        var order: [String?] = [], groups: [String?: [MediaItem]] = [:]
        for item in items {
            if groups[item.folder] == nil { order.append(item.folder) }
            groups[item.folder, default: []].append(item)
        }
        return order.map { ($0, groups[$0]!) }
    }

    // MARK: Selection

    private func click(_ item: MediaItem) {
        isFocused = true
        let keys = NSEvent.modifierFlags
        if keys.contains(.shift), let from = visible.firstIndex(where: { $0.id == anchor }),
           let to = visible.firstIndex(where: { $0.id == item.id }) {
            library.selection = Set(visible[min(from, to)...max(from, to)].map(\.id))
            return
        }
        if keys.contains(.command) {
            if library.selection.remove(item.id) == nil { library.selection.insert(item.id) }
        } else {
            library.selection = [item.id]
        }
        anchor = item.id
    }

    private func move(_ direction: MoveCommandDirection) -> UUID? {
        let rows = visible
        let current = rows.firstIndex { $0.id == anchor } ?? rows.firstIndex { library.selection.contains($0.id) }
        let next = direction == .up ? (current ?? 1) - 1 : direction == .down ? (current ?? -1) + 1 : -1
        guard rows.indices.contains(next) else { return nil }
        anchor = rows[next].id
        library.selection = [rows[next].id]
        return anchor
    }

    private func remove(_ ids: Set<UUID>) {
        let hasText = library.items.contains { ids.contains($0.id) && $0.state == .done }
        if hasText { removing = ids } else { library.remove(ids) }
    }

    /// For the whole selection if the clicked file is part of it.
    @ViewBuilder private func menu(for item: MediaItem) -> some View {
        let ids = library.selection.contains(item.id) ? library.selection : [item.id]
        let items = library.items.filter { ids.contains($0.id) }
        let done = items.filter { $0.state == .done }
        Button("Export…") { exports.ids = ids }.disabled(done.isEmpty)
        Button("Copy with Times") { library.copy(done, timed: true) }.disabled(done.isEmpty)
        Button("Copy Text") { library.copy(done, timed: false) }.disabled(done.isEmpty)
        Divider()
        Button("Transcribe Again") { library.redo(items) }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(items.map(\.url)) }
        Divider()
        Button("Remove", role: .destructive) { remove(ids) }
    }
}

private struct IndexRow: View {
    let item: MediaItem
    let isSelected: Bool
    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(item.title)
                .font(.ui(15, bold: isSelected)).lineLimit(1).truncationMode(.middle)
                .foregroundStyle(isSelected || isHovered ? Color.ink : Color.inkSoft)
            Spacer(minLength: 0)
            status.font(.ui(14)).foregroundStyle(isSelected ? Color.ink : Color.inkFaint).fixedSize()
        }
        .padding(.vertical, 6)
        .overlay(alignment: .leading) {
            if isSelected { CommaView(height: 15).foregroundStyle(Color.ink).offset(x: -16) }
        }
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .help(help)
    }

    private var help: String { if case .failed(let reason) = item.state { reason } else { item.url.path } }

    @ViewBuilder private var status: some View {
        switch item.state {
        case .waiting: Text("Waiting")
        case .working: Text("\(Int(item.progress * 100))%")
        case .done: Text(clock(item.duration))
        case .failed: Text(item.missingLanguage == nil ? "Failed" : "Language?").foregroundStyle(Color.alarm)
        }
    }
}

/// How far the whole queue is.
private struct QueueLine: View {
    @Environment(Library.self) private var library

    var body: some View {
        let done = library.finished.count, total = library.items.count
        if library.isWorking || library.hasWaiting || library.isScanning {
            VStack(alignment: .leading, spacing: 8) {
                let running = library.items.filter { $0.state == .working }.reduce(0) { $0 + $1.progress }
                Bar(value: (Double(done) + running) / Double(max(total, 1)))
                HStack(alignment: .firstTextBaseline) {
                    Text(library.isScanning ? "Reading folder…" : library.isPaused && !library.isWorking ? "Paused at \(done) of \(total)" : "\(done) of \(total) written")
                        .foregroundStyle(Color.inkSoft)
                    Spacer()
                    if library.hasWaiting {
                        Button(library.isPaused ? "Continue" : "Pause") { library.isPaused ? library.resume() : library.pause() }
                            .buttonStyle(WordButton(size: 14))
                            .help(library.isPaused ? "Go on with the queue" : "Stop after the current files")
                    }
                }
                .font(.ui(14))
            }
        }
    }
}
