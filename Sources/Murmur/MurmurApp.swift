import SwiftUI
import MurmurCore

@main struct MurmurApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("Murmur", id: "main") {
            ContentView()
                .murmurEnvironment(delegate)
                .frame(minWidth: 940, minHeight: 580)
        }
        .defaultSize(width: 1240, height: 800)
        .windowStyle(.hiddenTitleBar)
        .windowBackgroundDragBehavior(.enabled)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Add Files or Folders…") { delegate.chooseMedia() }.keyboardShortcut("o")
                Button("Record Meeting") { delegate.recorder.start() }
                    .keyboardShortcut("r")
                    .disabled(delegate.recorder.phase != .idle)
                Divider()
                Button("Export…") { delegate.exports.ids = delegate.library.selection }
                    .keyboardShortcut("e")
                    .disabled(!delegate.library.selectedItems.contains { $0.state == .done })
            }
            CommandGroup(replacing: .help) {}
        }

        Settings { SettingsView().murmurEnvironment(delegate) }
    }
}

/// Owns the app's state, so that files opened from Finder reach it even before a window exists.
final class AppDelegate: NSObject, NSApplicationDelegate {
    let preferences: Preferences
    let library: Library
    let packs: PackStore
    let recorder: Recorder
    let player = Player()
    let exports = ExportRequest()

    override init() {
        preferences = Preferences()
        library = Library(preferences: preferences)
        packs = PackStore(transcriber: library.transcriber)
        recorder = Recorder(library: library)
        super.init()
        packs.onInstall = { [library] in library.retry(with: $0) }
    }

    func applicationDidFinishLaunching(_: Notification) {
        // Space plays and pauses, and the side arrows go five seconds back or on, except while typing.
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [player] event in
            guard event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
                  player.isPlayable, let window = event.window, window.attachedSheet == nil, window.sheetParent == nil,
                  !(window.firstResponder is NSText) else { return event }
            switch event.keyCode {
            case 49: player.toggle()
            case 123: player.skip(-5)
            case 124: player.skip(5)
            default: return event
            }
            return nil
        }
    }

    func application(_: NSApplication, open urls: [URL]) { library.add(urls) }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        guard recorder.phase == .recording || recorder.phase == .saving else { return .terminateNow }
        Task {
            await recorder.stop()
            while recorder.phase != .idle { try? await Task.sleep(for: .milliseconds(100)) }
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func chooseMedia() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.message = "Choose videos, audio files or whole folders"
        panel.prompt = "Add"
        if panel.runModal() == .OK { library.add(panel.urls) }
    }
}

/// The files whose export sheet is open.
@Observable final class ExportRequest {
    var ids: Set<UUID> = []
}

extension View {
    func murmurEnvironment(_ delegate: AppDelegate) -> some View {
        environment(delegate.preferences)
            .environment(delegate.library)
            .environment(delegate.packs)
            .environment(delegate.recorder)
            .environment(delegate.player)
            .environment(delegate.exports)
            .environment(\.chooseMedia, ChooseMedia { delegate.chooseMedia() })
            .tint(.accent)
    }
}

struct ChooseMedia {
    var action: @MainActor () -> Void = {}
    func callAsFunction() { action() }
}

extension EnvironmentValues {
    private struct Key: @MainActor EnvironmentKey { static let defaultValue = ChooseMedia() }

    var chooseMedia: ChooseMedia {
        get { self[Key.self] }
        set { self[Key.self] = newValue }
    }
}
