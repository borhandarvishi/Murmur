import AVKit
import SwiftUI
import MurmurCore

/// One file: its picture, its sound and its text, which follow each other.
struct DetailView: View {
    let item: MediaItem
    @Environment(Library.self) private var library
    @Environment(PackStore.self) private var packs
    @Environment(Player.self) private var player
    @Environment(Preferences.self) private var preferences
    @Environment(ExportRequest.self) private var exports
    @Environment(\.openSettings) private var openSettings
    @State private var search = ""
    @State private var redoLanguage: String??
    @State private var hasCopied = false
    @State private var isFinding = false
    @FocusState private var isFindFocused: Bool
    @AppStorage("pictureWidth") private var pictureWidth = 270.0
    @State private var dragStart: Double?

    var body: some View {
        Page(title: item.title) {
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
        .onChange(of: item.transcript, initial: true) { player.transcript = item.transcript }
        .task {
            item.findMovedFile()
            library.hurry(item)
            await player.open(item.exists ? item.url : nil)
        }
        .onDisappear { player.pause() }
        .confirmationDialog("Transcribe again?", isPresented: Binding { redoLanguage != nil } set: { if !$0 { redoLanguage = nil } }) {
            Button("Transcribe Again", role: .destructive) { if let redoLanguage { library.redo([item], language: redoLanguage) } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("The corrections you typed will be lost.")
        }
    }

    // MARK: Header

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
        .buttonStyle(WordButton())
        .keyboardShortcut("f")
        .disabled(item.transcript == nil)
        Menu(hasCopied ? "Copied" : "Copy") {
            Button("With Times") { copy(timed: true) }
            Button("Text Only") { copy(timed: false) }
        }
        .menuStyle(.button).buttonStyle(WordButton()).menuIndicator(.hidden)
        .disabled(item.transcript == nil)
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
        Menu {
            Section("Transcribe again in") {
                Button("Detect Automatically") { redo(nil) }
                ForEach(packs.languages, id: \.self) { code in
                    Button(LanguageCatalog.name(code)) { redo(code) }
                }
            }
            Button("Get More Languages…") {
                preferences.settingsTab = "languages"
                openSettings()
            }
        } label: {
            HStack(spacing: 5) {
                Text(item.detectedLanguage.map(LanguageCatalog.name) ?? "Language")
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }
        }
        .menuStyle(.button).buttonStyle(WordButton()).menuIndicator(.hidden)
        .help("Transcribe this file again in another language")
        .disabled(item.state == .working)
    }

    private func redo(_ language: String?) {
        if item.isEdited { redoLanguage = .some(language) } else { library.redo([item], language: .some(language)) }
    }

    // MARK: Text

    @ViewBuilder private var content: some View {
        if case .failed(let reason) = item.state {
            if let code = item.missingLanguage, let pack = LanguageCatalog.pack(for: code) {
                Notice(title: "This sounds like \(LanguageCatalog.name(code))", detail: "Download the language once, and it works offline from then on.") {
                    DownloadButton(pack: pack) { library.retry(with: pack) }
                }
            } else {
                Notice(title: "This one didn’t work", detail: reason) { Button("Try again") { library.redo([item]) }.buttonStyle(SoftButton()) }
            }
        } else if let transcript = item.transcript, !transcript.segments.isEmpty {
            TranscriptView(transcript: transcript, search: search, canEdit: item.state == .done) { segment, text in
                library.edit(item, segment: segment, text: text)
            }
        } else if item.state == .done {
            Notice(title: "Nobody speaks in this file", detail: "If that’s wrong, pick its language next to the title.") {}
        } else if item.state == .working {
            Notice(title: "Listening…", detail: "The text appears here as it is written.") {}
        } else {
            Notice(title: library.isPaused ? "Paused" : "Waiting", detail: library.isPaused ? "The queue is paused." : "Its turn comes soon.") {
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
            VStack(alignment: .leading, spacing: 2) {
                Text(item.name).foregroundStyle(Color.inkSoft).lineLimit(2)
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.url]) }.buttonStyle(WordButton(size: 14))
            }
            .font(.ui(14))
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

private struct DownloadButton: View {
    let pack: LanguagePack
    let retry: () -> Void
    @Environment(PackStore.self) private var packs

    var body: some View {
        switch packs.statuses[pack.id] ?? .available {
        case .bundled, .installed: Button("Transcribe", action: retry).buttonStyle(PrimaryButton())
        case .downloading(let progress): Bar(value: progress).frame(width: 180)
        case .available: Button("Get language, \(pack.megabytes) MB") { packs.download(pack) }.buttonStyle(PrimaryButton())
        case .failed(let reason):
            VStack(spacing: 12) {
                Text(reason).font(.ui(15)).foregroundStyle(Color.alarm)
                Button("Try again") { packs.download(pack) }.buttonStyle(SoftButton())
            }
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
