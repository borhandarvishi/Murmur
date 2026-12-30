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
    @AppStorage("pictureWidth") private var pictureWidth = 380.0
    @State private var dragStart: Double?

    var body: some View {
        VStack(spacing: 0) {
            header
            HStack(alignment: .top, spacing: 0) {
                content.frame(maxWidth: .infinity, maxHeight: .infinity)
                if player.hasPicture { side }
            }
            if let transcript = item.transcript {
                Transport(levels: transcript.waveform ?? [], heard: item.state == .working ? item.progress : 1, duration: item.duration)
                    .padding([.horizontal, .bottom], 16)
                    .padding(.top, 8)
            }
        }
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

    private var header: some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.url.deletingPathExtension().lastPathComponent)
                    .font(.system(size: 17, weight: .semibold)).tracking(-0.2).lineLimit(1).truncationMode(.middle)
                Text(facts).font(.system(size: 12).monospacedDigit()).foregroundStyle(Color.inkSoft).lineLimit(1)
            }
            Spacer(minLength: 20)
            SearchField(text: $search, prompt: "Find in text").frame(width: 170).disabled(item.transcript == nil)
            languageMenu
            Menu {
                Button("With Times") { copy(timed: true) }
                Button("Text Only") { copy(timed: false) }
            } label: {
                Label("Copy", systemImage: hasCopied ? "checkmark" : "doc.on.doc").contentTransition(.symbolEffect(.replace))
            }
            .menuStyle(.button).buttonStyle(IconButton()).menuIndicator(.hidden)
            .help("Copy the transcript")
            .disabled(item.transcript == nil)
            Button("Export") { exports.ids = [item.id] }
                .buttonStyle(PrimaryButton())
                .disabled(item.state != .done)
                .padding(.leading, 6)
        }
        .padding(.horizontal, 24)
        .frame(height: 72)
    }

    private var facts: String {
        var facts: [String] = []
        if item.duration > 0 { facts.append(clock(item.duration)) }
        if let language = item.detectedLanguage { facts.append(LanguageCatalog.name(language)) }
        switch item.state {
        case .working: facts.append("\(Int(item.progress * 100))%")
        case .done:
            let words = item.transcript?.segments.reduce(0) { $0 + $1.text.split(separator: " ").count } ?? 0
            facts.append("\(words.formatted()) words")
        default: break
        }
        facts.append(item.url.pathExtension.uppercased())
        return facts.joined(separator: "  ·  ")
    }

    private func copy(timed: Bool) {
        library.copy([item], timed: timed)
        withAnimation { hasCopied = true }
        Task {
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation { hasCopied = false }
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
            Label("Language", systemImage: "globe")
        }
        .menuStyle(.button).buttonStyle(IconButton()).menuIndicator(.hidden)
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
                notice("This sounds like \(LanguageCatalog.name(code))", "Download the language once, and it works offline from then on.") {
                    DownloadButton(pack: pack) { library.retry(with: pack) }
                }
            } else {
                notice("This one didn’t work", reason) { Button("Try again") { library.redo([item]) }.buttonStyle(SoftButton()) }
            }
        } else if let transcript = item.transcript, !transcript.segments.isEmpty {
            TranscriptView(transcript: transcript, search: search, canEdit: item.state == .done) { segment, text in
                library.edit(item, segment: segment, text: text)
            }
        } else if item.state == .done {
            notice("Nobody speaks in this file", "If that’s wrong, pick its language with the globe button.") {}
        } else if item.state == .working {
            notice("Listening…", "The text appears here as it is written.") {}
        } else {
            notice(library.isPaused ? "Paused" : "Waiting", library.isPaused ? "The queue is paused." : "Its turn comes soon.") {
                if library.isPaused { Button("Continue") { library.resume() }.buttonStyle(SoftButton()) }
            }
        }
    }

    private func notice(_ title: String, _ detail: String, @ViewBuilder action: () -> some View) -> some View {
        VStack(spacing: 8) {
            Text(title).font(.system(size: 22, weight: .semibold)).tracking(-0.3)
            Text(detail).font(.system(size: 14)).foregroundStyle(Color.inkSoft).multilineTextAlignment(.center)
            action().padding(.top, 12)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Picture

    private var side: some View {
        PictureView(player: player.player)
            .aspectRatio(player.aspect, contentMode: .fit)
            .clipShape(.rect(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(Color.hairline) }
            .shadow(color: .black.opacity(0.18), radius: 18, y: 8)
            .onTapGesture { player.toggle() }
            .frame(width: pictureWidth)
            .frame(maxHeight: .infinity, alignment: .top)
            .padding(.trailing, 24)
            .padding(.top, 4)
            .overlay(alignment: .leading) {
                Color.clear.frame(width: 14).contentShape(.rect).offset(x: -7)
                    .pointerStyle(.frameResize(position: .leading))
                    .gesture(DragGesture(coordinateSpace: .global).onChanged { drag in
                        let start = dragStart ?? pictureWidth
                        dragStart = start
                        pictureWidth = min(max(start - drag.translation.width, 240), 720)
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
                Text(reason).font(.system(size: 13)).foregroundStyle(Color.accent)
                Button("Try again") { packs.download(pack) }.buttonStyle(SoftButton())
            }
        }
    }
}

// MARK: - Playback

/// Play, and the whole recording as a wave to jump around in.
private struct Transport: View {
    let levels: [Float]
    let heard: Double
    let duration: Double
    @Environment(Player.self) private var player
    @State private var hover: Double?

    var body: some View {
        HStack(spacing: 16) {
            Button(player.isPlaying ? "Pause" : "Play", systemImage: player.isPlaying ? "pause.fill" : "play.fill") { player.toggle() }
                .labelStyle(.iconOnly)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 42, height: 42)
                .background(player.isPlayable ? Color.accent : Color.inkFaint, in: .circle)
                .contentShape(.circle)
                .contentTransition(.symbolEffect(.replace))
                .buttonStyle(.plain)
                .disabled(!player.isPlayable)
                .help(player.isPlayable ? "Space" : "macOS can’t play this format. The transcript still works.")
            Text(clock(player.time)).font(.time(13)).frame(minWidth: 40, alignment: .trailing)
            GeometryReader { area in
                WaveformView(levels: levels, extent: heard, played: player.time / length)
                    .contentShape(.rect)
                    .overlay(alignment: .leading) {
                        if let hover {
                            Rectangle().fill(Color.ink.opacity(0.5)).frame(width: 1).offset(x: hover * area.size.width)
                            Text(clock(hover * length)).font(.time(11))
                                .padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.raised, in: .capsule)
                                .fixedSize()
                                .offset(x: min(hover * area.size.width + 6, area.size.width - 44), y: -20)
                        }
                    }
                    .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                        player.seek(to: min(max(drag.location.x / area.size.width, 0), 1) * length)
                    })
                    .onContinuousHover { phase in
                        if case .active(let place) = phase { hover = min(max(place.x / area.size.width, 0), 1) } else { hover = nil }
                    }
            }
            .frame(height: 40)
            .accessibilityElement()
            .accessibilityLabel("Position")
            .accessibilityValue(clock(player.time))
            .accessibilityAdjustableAction { player.seek(to: min(max(player.time + ($0 == .increment ? 5 : -5), 0), length)) }
            Text(clock(length)).font(.time(13)).foregroundStyle(Color.inkSoft).frame(minWidth: 40, alignment: .leading)
            Menu {
                ForEach([0.75, 1, 1.25, 1.5, 2] as [Float], id: \.self) { rate in
                    Button("\(speed(rate))") { player.rate = rate }
                }
            } label: {
                Text(speed(player.rate)).font(.time(12)).foregroundStyle(Color.inkSoft).frame(width: 40, height: 26)
                    .background(Color.raised, in: .capsule)
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
            .help("Playback speed")
        }
        .padding(.leading, 12)
        .padding(.trailing, 16)
        .frame(height: 66)
        .background(Color.sidebar, in: .rect(cornerRadius: 20))
    }

    private var length: Double { max(duration, 0.1) }

    private func speed(_ rate: Float) -> String { String(format: "%g×", rate) }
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
