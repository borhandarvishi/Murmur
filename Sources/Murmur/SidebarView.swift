import SwiftUI
import MurmurCore

struct SidebarView: View {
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
            HStack(spacing: 8) {
                LogoView(size: 24, ink: .ink)
                Text("Murmur").font(.system(size: 16, weight: .semibold)).tracking(-0.2)
                Spacer()
                SettingsLink { Label("Settings", systemImage: "gearshape") }.buttonStyle(IconButton(size: 28)).help("Settings")
            }
            .padding(.top, 48)
            .padding(.horizontal, 16)

            HStack(spacing: 8) {
                Button { chooseMedia() } label: { Label("Add media", systemImage: "plus").frame(maxWidth: .infinity) }
                    .buttonStyle(PrimaryButton())
                Menu {
                    ForEach(packs.languages, id: \.self) { code in
                        Button("Record in \(LanguageCatalog.name(code))") {
                            library.preferences.recordingLanguage = code
                            recorder.start()
                        }
                    }
                } label: {
                    Label("Record", systemImage: "mic.fill")
                } primaryAction: {
                    recorder.start()
                }
                    .menuStyle(.button)
                    .buttonStyle(SoftButton())
                    .fixedSize()
                    .help("Record in \(LanguageCatalog.name(library.preferences.recordingLanguage)). Hold for other languages.")
                    .disabled(recorder.phase != .idle)
            }
            .padding(.horizontal, 14)
            .padding(.top, 16)

            if library.items.isEmpty {
                Spacer()
            } else {
                SearchField(text: $search, prompt: "Find a file").padding(.horizontal, 14).padding(.top, 12)
                list
                QueueCard().padding(12)
            }
        }
        .background(Color.sidebar)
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
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(sections, id: \.folder) { section in
                        if let folder = section.folder {
                            Text(folder.replacing("/", with: "  ›  "))
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(Color.inkFaint)
                                .lineLimit(1).truncationMode(.head)
                                .padding(.horizontal, 8).padding(.top, 14).padding(.bottom, 4)
                        }
                        ForEach(section.items) { item in
                            MediaRow(item: item, isSelected: library.selection.contains(item.id))
                                .id(item.id)
                                .onTapGesture { click(item) }
                                .contextMenu { menu(for: item) }
                                .accessibilityAddTraits(library.selection.contains(item.id) ? [.isButton, .isSelected] : .isButton)
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
            }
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

private struct MediaRow: View {
    let item: MediaItem
    let isSelected: Bool
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 11) {
            Thumbnail(url: item.url)
                .overlay {
                    if item.state == .working {
                        Color.black.opacity(0.5).clipShape(.rect(cornerRadius: 7))
                        Circle().stroke(.white.opacity(0.25), lineWidth: 2.5).frame(width: 20)
                        Circle().trim(from: 0, to: item.progress).stroke(LogoView.warm, style: .init(lineWidth: 2.5, lineCap: .round))
                            .rotationEffect(.degrees(-90)).frame(width: 20)
                            .animation(.linear(duration: 0.3), value: item.progress)
                    }
                }
            VStack(alignment: .leading, spacing: 3) {
                Text(item.url.deletingPathExtension().lastPathComponent)
                    .font(.system(size: 13, weight: .medium)).lineLimit(1).truncationMode(.middle)
                status.font(.system(size: 11).monospacedDigit()).foregroundStyle(Color.inkSoft).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(7)
        .background(isSelected ? Color.accent.opacity(0.16) : isHovered ? Color.raised.opacity(0.7) : .clear, in: .rect(cornerRadius: 11))
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .help(item.url.path)
    }

    @ViewBuilder private var status: some View {
        switch item.state {
        case .waiting: Text("Waiting")
        case .working: Text("Transcribing \(Int(item.progress * 100))%")
        case .done: Text("\(clock(item.duration))  ·  \(LanguageCatalog.name(item.detectedLanguage ?? ""))")
        case .failed(let reason): Text(reason).foregroundStyle(Color.accent)
        }
    }
}

/// How far the whole queue is.
private struct QueueCard: View {
    @Environment(Library.self) private var library

    var body: some View {
        let done = library.finished.count, total = library.items.count
        let isActive = library.isWorking || library.hasWaiting
        if isActive || library.isScanning {
            VStack(alignment: .leading, spacing: 9) {
                HStack {
                    Text(library.isScanning ? "Reading folder…" : library.isPaused && !library.isWorking ? "Paused" : "Transcribing")
                        .font(.system(size: 12, weight: .semibold))
                    Spacer()
                    Text("\(done) of \(total)").font(.time(12)).foregroundStyle(Color.inkSoft)
                    if library.hasWaiting {
                        Button(library.isPaused ? "Continue" : "Pause", systemImage: library.isPaused ? "play.fill" : "pause.fill") {
                            library.isPaused ? library.resume() : library.pause()
                        }
                        .buttonStyle(IconButton(size: 24))
                        .help(library.isPaused ? "Continue" : "Stop after the current files")
                    }
                }
                let running = library.items.filter { $0.state == .working }.reduce(0) { $0 + $1.progress }
                Bar(value: (Double(done) + running) / Double(max(total, 1)))
            }
            .padding(12)
            .background(Color.raised, in: .rect(cornerRadius: 13))
        }
    }
}

struct Bar: View {
    let value: Double

    var body: some View {
        GeometryReader { area in
            Capsule().fill(Color.hairline)
            Capsule().fill(Color.accent).frame(width: max(4, area.size.width * min(value, 1)))
                .animation(.smooth, value: value)
        }
        .frame(height: 4)
        .accessibilityElement()
        .accessibilityValue("\(Int(value * 100)) percent")
    }
}

struct SearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(Color.inkFaint)
            TextField(prompt, text: $text).textFieldStyle(.plain).font(.system(size: 13))
            if !text.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Color.inkFaint)
            }
        }
        .padding(.horizontal, 11)
        .frame(height: 32)
        .background(Color.raised, in: .capsule)
    }
}
