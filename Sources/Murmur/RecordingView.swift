import SwiftUI
import MurmurCore

/// The microphone is on: birds arrive with the sound, and the text appears as people speak.
struct RecordingView: View {
    @Environment(Recorder.self) private var recorder
    @Environment(Preferences.self) private var preferences

    var body: some View {
        Page(title: "Recording", hasIndex: false) {
            Text(LanguageCatalog.name(preferences.recordingLanguage))
        } actions: {
            Button(recorder.phase == .saving ? "Saving…" : "Finish") { Task { await recorder.stop() } }
                .buttonStyle(PrimaryButton())
                .disabled(recorder.phase != .recording)
        } sound: {
            LiveFlock()
        } content: {
            if let transcript = recorder.transcript, !transcript.segments.isEmpty {
                TranscriptView(transcript: transcript, followsEnd: true)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
            } else {
                Text(recorder.phase == .recording ? "Go ahead, it’s listening." : "Getting the microphone ready…")
                    .font(.ui(24))
                    .foregroundStyle(Color.inkSoft)
                    .padding(.top, 12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
    }
}

private struct LiveFlock: View {
    @Environment(Recorder.self) private var recorder
    @Environment(\.accessibilityReduceMotion) private var isStill

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: recorder.phase != .recording)) { moment in
            Canvas { context, size in
                Flock.drawLive(context, size: size, sounds: recorder.sounds, head: size.width - 60, now: moment.date, isStill: isStill)
            }
            .overlay(alignment: .trailing) {
                Rectangle().fill(Color.ink).frame(width: 1).padding(.trailing, 60)
            }
            .overlay(alignment: .topTrailing) {
                Text(clock(recorder.phase == .starting ? 0 : moment.date.timeIntervalSince(recorder.startedAt)))
                    .font(.ui(14))
                    .foregroundStyle(Color.page)
                    .frame(width: 60, height: 24)
                    .background(Color.ink)
            }
        }
        .accessibilityHidden(true)
    }
}
