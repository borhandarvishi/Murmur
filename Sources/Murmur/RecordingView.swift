import SwiftUI
import MurmurCore

/// The microphone is on: the text appears as people speak.
struct RecordingView: View {
    @Environment(Recorder.self) private var recorder
    @Environment(Preferences.self) private var preferences

    var body: some View {
        VStack(spacing: 0) {
            if let transcript = recorder.transcript, !transcript.segments.isEmpty {
                TranscriptView(transcript: transcript, followsEnd: true).padding(.top, 20)
            } else {
                Text(recorder.phase == .recording ? "Listening. Start speaking." : "Getting the microphone ready…")
                    .font(.system(size: 26, weight: .semibold))
                    .tracking(-0.4)
                    .foregroundStyle(Color.inkFaint)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack(spacing: 20) {
                VStack(alignment: .leading, spacing: 2) {
                    TimelineView(.periodic(from: recorder.startedAt, by: 1)) { context in
                        Text(recorder.phase == .starting ? "0:00" : clock(context.date.timeIntervalSince(recorder.startedAt)))
                            .font(.system(size: 22, weight: .semibold).monospacedDigit())
                    }
                    Text(LanguageCatalog.name(preferences.recordingLanguage)).font(.system(size: 12)).foregroundStyle(Color.inkSoft)
                }
                .frame(width: 90, alignment: .leading)
                WaveformView(levels: recorder.levels, played: 1).frame(height: 44)
                Button { Task { await recorder.stop() } } label: {
                    Label(recorder.phase == .saving ? "Saving…" : "Finish", systemImage: "stop.fill")
                }
                .buttonStyle(PrimaryButton())
                .disabled(recorder.phase != .recording)
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .background(Color.sidebar, in: .rect(cornerRadius: 20))
            .padding(16)
        }
    }
}
