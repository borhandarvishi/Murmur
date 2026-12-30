import SwiftUI
import MurmurCore

/// The microphone is on: birds arrive with the sound, and the text appears as people speak.
struct RecordingView: View {
    @Environment(Recorder.self) private var recorder
    @State private var isDiscarding = false

    var body: some View {
        let isLive = recorder.phase == .recording || recorder.phase == .paused
        Page(title: recorder.title) {
        } facts: {
            Text(LanguageCatalog.name(recorder.language))
        } actions: {
            Button("Discard") { isDiscarding = true }.buttonStyle(WordButton()).disabled(!isLive)
            Button { recorder.togglePause() } label: {
                Label(recorder.phase == .paused ? "Go on" : "Pause", systemImage: recorder.phase == .paused ? "mic.fill" : "pause.fill")
            }
            .buttonStyle(SoftButton()).disabled(!isLive)
            Button { Task { await recorder.stop() } } label: {
                Label(recorder.phase == .saving ? "Saving…" : "Finish", systemImage: "stop.fill")
            }
            .buttonStyle(PrimaryButton()).disabled(!isLive)
        } sound: {
            LiveFlock()
        } content: {
            if let transcript = recorder.transcript, !transcript.segments.isEmpty {
                TranscriptView(transcript: transcript, followsEnd: true)
            } else {
                Notice(title: recorder.phase == .starting ? "Starting…" : "Listening") {}
            }
        }
        .confirmationDialog("Discard this recording?", isPresented: $isDiscarding) {
            Button("Discard", role: .destructive) { Task { await recorder.discard() } }
            Button("Keep Recording", role: .cancel) {}
        }
    }
}

private struct LiveFlock: View {
    @Environment(Recorder.self) private var recorder
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: recorder.phase != .recording)) { moment in
            let elapsed = recorder.elapsed(at: moment.date)
            Canvas { context, size in
                Flock.drawLive(context, size: size, sounds: recorder.sounds, head: size.width - 64, elapsed: elapsed, isStill: isStill)
            }
            .overlay(alignment: .trailing) { Rectangle().fill(Color.ink).frame(width: 1).padding(.trailing, 64) }
            .overlay(alignment: .topTrailing) {
                HStack(spacing: 7) {
                    Circle().fill(recorder.phase == .recording ? Color.live : .clear).strokeBorder(Color.page, lineWidth: recorder.phase == .recording ? 0 : 1)
                        .frame(width: 8, height: 8)
                    Text(clock(elapsed))
                }
                .font(.ui(14))
                .foregroundStyle(Color.page)
                .frame(minWidth: 64, minHeight: 24)
                .background(Color.ink)
            }
        }
        .accessibilityHidden(true)
    }
}
