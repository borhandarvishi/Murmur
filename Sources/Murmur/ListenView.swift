import SwiftUI
import MurmurCore

/// What plays on this Mac, in large lines that rise as they are spoken, above a flock that moves with the sound.
struct ListenView: View {
    @Environment(Listener.self) private var listener
    @Environment(Preferences.self) private var preferences
    @State private var isPickingLanguage = false

    var body: some View {
        GeometryReader { window in
            VStack(spacing: 0) {
                bar.frame(height: 32).padding(.top, 44)
                Group {
                    if listener.isBlocked { blocked } else {
                        let size = min(max(window.size.width / 23, 38), 72)
                        LyricsView(size: size, count: max(3, Int((window.size.height * 0.66 - 110) / (size * 1.55))))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                ListenFlock().frame(height: window.size.height * 0.24)
            }
            .padding(.horizontal, 56)
            .padding(.bottom, window.size.height * 0.1)
        }
        .background { SkyView() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in listener.retry() }
    }

    private var bar: some View {
        HStack(spacing: 20) {
            if listener.sources.isEmpty {
                Text("Play something").font(.ui(17))
            } else {
                SourceList()
            }
            Spacer()
            Button { isPickingLanguage = true } label: {
                HStack(spacing: 5) {
                    Text(LanguageCatalog.name(listener.language))
                    Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                }
            }
            .wordButton()
            .popover(isPresented: $isPickingLanguage, arrowEdge: .bottom) {
                LanguageList(selected: listener.language, onlyInstalled: true) { code in
                    isPickingLanguage = false
                    preferences.listeningLanguage = code
                    listener.change(to: code)
                }
            }
            Button("Copy") { listener.copy() }.wordButton().disabled(listener.lines.isEmpty)
            Button { listener.isFloating = true } label: { Label("Over a film", systemImage: "pip") }.buttonStyle(SoftButton())
            Button { listener.stop() } label: { Label("Finish", systemImage: "stop.fill") }
                .buttonStyle(PrimaryButton())
                .keyboardShortcut(.cancelAction)
        }
    }

    private var blocked: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Let Murmur hear this Mac").font(.ui(38))
            Text("Turn on Murmur under System Audio Recording.").font(.ui(18))
            Button("Open System Settings") {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
            }
            .buttonStyle(PrimaryButton())
        }
        .padding(.bottom, 40)
    }
}

/// The last lines. Older ones fade as they move up.
struct LyricsView: View {
    let size: Double
    var count = 6
    @Environment(Listener.self) private var listener
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        let lines = Array(listener.lines.suffix(count))
        TimelineView(.periodic(from: .now, by: 1)) { moment in
            // Between two songs, or while nobody speaks, the words step back.
            let isQuiet = listener.elapsed(at: moment.date) - listener.changedAt > 7
            VStack(alignment: .leading, spacing: size * 0.3) {
                ForEach(Array(lines.enumerated()), id: \.element.id) { index, line in
                    let age = Double(lines.count - 1 - index)
                    LyricLine(line: line, size: size)
                        .opacity(isQuiet ? 0.22 : age == 0 ? 1 : max(0.5 - age * 0.09, 0.08))
                        .blur(radius: isStill ? 0 : min(age * 0.35, 1.6))
                        .scaleEffect(age == 0 || isStill ? 1 : 0.94, anchor: .leading)
                        .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: isStill ? 0 : size * 0.5)), removal: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .animation(.smooth(duration: 0.55), value: lines.last?.id)
            .animation(.smooth(duration: 1.2), value: isQuiet)
        }
        .direction(of: listener.language)
    }
}

/// One line, whose words appear one after the other.
struct LyricLine: View {
    let line: Lyrics.Line
    let size: Double

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.25) {
            ForEach(Array(line.words.enumerated()), id: \.offset) { _, word in
                Text(word).font(.ui(size, bold: true)).fixedSize()
                    // A word that is corrected changes at once, or both would be seen on top of each other.
                    .contentTransition(.identity)
                    .transition(.opacity.combined(with: .blurReplace))
            }
        }
        .animation(.easeOut(duration: 0.35), value: line.words.count)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(line.text)
    }
}

private struct ListenFlock: View {
    @Environment(Listener.self) private var listener
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: listener.phase != .listening || listener.isFloating)) { moment in
            Canvas { context, size in
                Flock.drawLive(context, size: size, sounds: listener.sounds, head: size.width - 12,
                               elapsed: listener.elapsed(at: moment.date), isStill: isStill)
            }
        }
        .accessibilityHidden(true)
    }
}
