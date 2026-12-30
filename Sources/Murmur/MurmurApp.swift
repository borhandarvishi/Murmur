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
                Button("Add Files…") { delegate.intake.present(in: delegate.browser.filter) }.keyboardShortcut("o")
                    .disabled(delegate.isBusy)
                Button("Record…") { delegate.recorder.ask() }.keyboardShortcut("r").disabled(delegate.isBusy)
                Button("Listen to This Mac…") { delegate.listener.ask() }.keyboardShortcut("l").disabled(delegate.isBusy)
                Button("New Folder…") { delegate.browser.naming = .newFolder([]) }.keyboardShortcut("n", modifiers: [.command, .shift])
                Divider()
                Button("Export…") { delegate.exports.ids = delegate.browser.chosen }
                    .keyboardShortcut("e")
                    .disabled(!delegate.library.items.contains { delegate.browser.chosen.contains($0.id) && $0.state == .done })
                Button("Rename…") { delegate.browser.naming = delegate.browser.chosen.first.map { .item($0) } }
                    .disabled(delegate.browser.chosen.count != 1)
                Button("Delete…") { delegate.browser.deleting = delegate.browser.chosen }
                    .keyboardShortcut(.delete)
                    .disabled(delegate.browser.chosen.isEmpty)
            }
            CommandGroup(before: .toolbar) {
                Button("All Projects") { delegate.browser.close() }.keyboardShortcut("[").disabled(delegate.browser.opened == nil)
                Divider()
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
    let listener: Listener
    let player = Player()
    let browser: Browser
    let intake: Intake
    let exports = ExportRequest()

    override init() {
        preferences = Preferences()
        library = Library(preferences: preferences)
        packs = PackStore(transcriber: library.transcriber)
        recorder = Recorder(library: library)
        listener = Listener(library: library)
        browser = Browser(library: library)
        intake = Intake(library: library)
        super.init()
        packs.onInstall = { [library] in library.retry(with: $0) }
        recorder.onFinish = { [browser] in browser.open($0) }
        listener.onStart = { [player] in if player.isPlaying { player.toggle() } }
    }

    var isBusy: Bool { recorder.isRunning || listener.isRunning }

    func applicationDidFinishLaunching(_: Notification) {
        preferences.look.apply()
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

    func application(_: NSApplication, open urls: [URL]) {
        intake.present(in: browser.filter)
        intake.add(urls)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_: NSApplication) -> NSApplication.TerminateReply {
        guard recorder.isRunning, recorder.phase != .starting else { return .terminateNow }
        Task {
            await recorder.stop()
            while recorder.phase != .idle { try? await Task.sleep(for: .milliseconds(100)) }
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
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
            .environment(delegate.listener)
            .environment(delegate.player)
            .environment(delegate.exports)
            .environment(delegate.browser)
            .environment(delegate.intake)
            .tint(.accent)
    }
}
