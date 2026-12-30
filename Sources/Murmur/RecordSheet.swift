import SwiftUI
import MurmurCore

/// Asks for the language and a name before the microphone goes on.
struct RecordSheet: View {
    @Environment(Recorder.self) private var recorder
    @Environment(Library.self) private var library
    @Environment(Browser.self) private var browser
    @Environment(Preferences.self) private var preferences
    @State private var title = ""
    @State private var destination = Library.Destination.none

    var body: some View {
        @Bindable var preferences = preferences
        VStack(spacing: 0) {
            ZStack {
                SkyView()
                VStack(spacing: 12) {
                    Image(systemName: "mic.fill").font(.system(size: 38))
                    Text(Microphone.name ?? "No microphone").font(.ui(15))
                }
            }
            .frame(height: 170)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 20, verticalSpacing: 18) {
                GridRow {
                    label("Language")
                    LanguageChips(language: $preferences.recordingLanguage)
                }
                GridRow {
                    label("Name")
                    TextField(Recorder.defaultTitle(), text: $title).textFieldStyle(.plain).font(.ui(16))
                        .padding(.vertical, 4)
                        .overlay(alignment: .bottom) { Rectangle().fill(Color.ink.opacity(0.4)).frame(height: 1) }
                }
                GridRow {
                    label("Folder")
                    FolderMenu(destination: $destination)
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 20)
            HStack(spacing: 12) {
                Spacer()
                Button("Cancel") { recorder.isAsking = false }.buttonStyle(SoftButton()).keyboardShortcut(.cancelAction)
                LanguageGate(language: preferences.recordingLanguage, title: "Start recording", action: start)
                    .disabled(Microphone.name == nil)
            }
            .padding(28)
        }
        .frame(width: 560)
        .background(Color.page)
        .foregroundStyle(Color.ink)
        .onAppear { if case .folder(let id) = browser.filter { destination = .folder(id) } }
    }

    private func label(_ text: String) -> some View { Text(text).font(.ui(15)).foregroundStyle(Color.inkSoft) }

    private func start() {
        let place: UUID? = switch destination {
        case .folder(let id): id
        case .new(let name): library.folder(named: name)
        case .none, .original: nil
        }
        recorder.isAsking = false
        recorder.start(language: preferences.recordingLanguage, title: title, place: place)
    }
}
