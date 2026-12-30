import AVKit
import SwiftUI
import MurmurCore

/// One file: its picture, its sound and its text, which follow each other.
struct DetailView: View {
    let item: MediaItem
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(Browser.self) private var browser
    @Environment(ExportRequest.self) private var exports
    @State private var search = ""
    @State private var redoLanguage: String??
    @State private var isPickingLanguage = false
    @State private var hasCopied = false
    @State private var isFinding = false
    @FocusState private var isFindFocused: Bool
    @AppStorage("pictureWidth") private var pictureWidth = 270.0
    @State private var dragStart: Double?

    var body: some View {
        Page(title: item.title, sunFollowsPlayer: true) {
            crumb
        } facts: {
            facts
        } actions: {
            actions
        } sound: {
            if let transcript = item.transcript {
                FlockTimeline(levels: transcript.waveform ?? [], heard: item.state == .working ? item.progress : 1, duration: item.duration)
            } else {
                Color.clear
            }
        } content: {
            HStack(alignment: .top, spacing: 36) {
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
                if player.hasPicture { side }
            }
        }
        .task {
            item.findMovedFile()
            library.hurry(item)
            await player.open(item.exists ? item.url : nil)
            (player.transcript, player.length) = (item.transcript, item.duration)
            if !browser.openedQuery.isEmpty { (search, isFinding) = (browser.openedQuery, true) }
        }
        .onChange(of: item.transcript) { (player.transcript, player.length) = (item.transcript, item.duration) }
        .onDisappear { player.pause() }
        .confirmationDialog("Transcribe again?", isPresented: Binding { redoLanguage != nil } set: { if !$0 { redoLanguage = nil } }) {
            Button("Transcribe Again", role: .destructive) { if let redoLanguage { library.redo([item], language: redoLanguage) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The corrections you typed will be lost.")
        }
    }

    // MARK: Header

    @ViewBuilder private var crumb: some View {
        Button { browser.close() } label: {
            HStack(spacing: 5) {
                Image(systemName: "chevron.left").font(.system(size: 10, weight: .semibold))
                Text(library.folders.first { $0.id == item.place && browser.filter == .folder($0.id) }?.name ?? "All projects")
            }
        }
        .wordButton()
        Spacer()
        HStack(spacing: 2) { neighbors }.padding(.trailing, -8)
    }

    private var neighbors: some View {
        ForEach([-1, 1], id: \.self) { step in
            let next = browser.neighbor(step)
            Button(step < 0 ? "Previous" : "Next", systemImage: step < 0 ? "chevron.up" : "chevron.down") { if let next { browser.open(next) } }
                .buttonStyle(IconButton(symbol: 13, side: 30))
                .keyboardShortcut(step < 0 ? .upArrow : .downArrow)
                .help(next?.title ?? "")
                .disabled(next == nil)
        }
    }

    @ViewBuilder private var facts: some View {
        if item.state == .working { Text("Writing, \(Int(item.progress * 100))%") }
        else if item.duration > 0 { Text(clock(item.duration)) }
        languageMenu
    }

    @ViewBuilder private var actions: some View {
        if isFinding {
            SearchField(text: $search, prompt: "Find in text")
                .frame(width: 190)
                .focused($isFindFocused)
                .onAppear { isFindFocused = true }
                .onExitCommand { (search, isFinding) = ("", false) }
        }
        Button(isFinding ? "Done" : "Find") {
            if isFinding { search = "" }
            isFinding.toggle()
        }
        .wordButton()
        .keyboardShortcut("f")
        .disabled(item.transcript == nil)
        Menu(hasCopied ? "Copied" : "Copy") {
            Button("With Times") { copy(timed: true) }
            Button("Text Only") { copy(timed: false) }
        }
        .menuStyle(.button).wordButton().menuIndicator(.hidden)
        .disabled(item.transcript == nil)
        Menu("More", systemImage: "ellipsis") {
            Button("Rename…") { browser.naming = .item(item.id) }
            Menu("Move to") { MoveMenu(ids: [item.id]) }
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }
            Divider()
            Button("Delete…", role: .destructive) { browser.deleting = [item.id] }
        }
        .menuStyle(.button).buttonStyle(IconButton(symbol: 15)).menuIndicator(.hidden)
        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
        .padding(.horizontal, -9)
        Button("Export") { exports.ids = [item.id] }
            .buttonStyle(PrimaryButton())
            .disabled(item.state != .done)
    }

    private func copy(timed: Bool) {
        library.copy([item], timed: timed)
        hasCopied = true
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            hasCopied = false
        }
    }

    private var languageMenu: some View {
        Button { isPickingLanguage = true } label: {
            HStack(spacing: 5) {
                Text(item.detectedLanguage.map(LanguageCatalog.name) ?? "Language")
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }
        }
        .wordButton()
        .help("Transcribe again in another language")
        .disabled(item.state == .working)
        .popover(isPresented: $isPickingLanguage, arrowEdge: .bottom) {
            LanguageList(selected: item.detectedLanguage) { code in
                isPickingLanguage = false
                redo(code)
            }
        }
    }

    private func redo(_ language: String?) {
        if item.isEdited { redoLanguage = .some(language) } else { library.redo([item], language: .some(language)) }
    }

    // MARK: Text

    @ViewBuilder private var content: some View {
        if case .failed(let reason) = item.state {
            if let code = item.missingLanguage {
                Notice(title: "This is \(LanguageCatalog.name(code))") {
                    LanguageGate(language: code, title: "Transcribe") { library.redo([item]) }
                }
            } else {
                Notice(title: "This one didn’t work", detail: reason) { Button("Try again") { library.redo([item]) }.buttonStyle(SoftButton()) }
            }
        } else if let transcript = item.transcript, !transcript.segments.isEmpty {
            TranscriptView(transcript: transcript, search: search, canEdit: item.state == .done) { segment, text in
                library.edit(item, segment: segment, text: text)
            }
        } else if item.state == .done {
            Notice(title: "Nobody speaks here") {}
        } else if item.state == .working {
            Notice(title: "Listening…") {}
        } else {
            Notice(title: library.isPaused ? "Paused" : "Waiting") {
                if library.isPaused { Button("Continue") { library.resume() }.buttonStyle(SoftButton()) }
            }
        }
    }

    // MARK: Picture

    private var side: some View {
        VStack(alignment: .leading, spacing: 10) {
            PictureView(player: player.player)
                .aspectRatio(player.aspect, contentMode: .fit)
                .onTapGesture { player.toggle() }
            Text(item.name).font(.ui(14)).foregroundStyle(Color.inkSoft).lineLimit(2)
        }
        .frame(width: pictureWidth)
        .padding(.top, 8)
        .overlay(alignment: .leading) {
            Color.clear.frame(width: 16).contentShape(.rect).offset(x: -16)
                .pointerStyle(.frameResize(position: .leading))
                .gesture(DragGesture(coordinateSpace: .global).onChanged { drag in
                    let start = dragStart ?? pictureWidth
                    dragStart = start
                    pictureWidth = min(max(start - drag.translation.width, 200), 560)
                }.onEnded { _ in dragStart = nil })
        }
    }
}

private struct PictureView: NSViewRepresentable {
    let player: AVPlayer

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .none
        view.videoGravity = .resizeAspectFill
        view.player = player
        return view
    }

    func updateNSView(_ view: AVPlayerView, context: Context) {}
}
