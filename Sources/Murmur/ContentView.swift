import SwiftUI
import MurmurCore

struct ContentView: View {
    @Environment(Library.self) private var library
    @Environment(Browser.self) private var browser
    @Environment(Intake.self) private var intake
    @Environment(Recorder.self) private var recorder
    @Environment(Listener.self) private var listener
    @Environment(Player.self) private var player
    @Environment(ExportRequest.self) private var exports
    @State private var isDropping = false
    @State private var name = ""

    var body: some View {
        @Bindable var intake = intake
        @Bindable var recorder = recorder
        @Bindable var listener = listener
        GeometryReader { window in
            screen
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .environment(\.windowHeight, window.size.height)
        }
        .background(Color.page)
        .foregroundStyle(Color.ink)
        .ignoresSafeArea()
        .dropDestination(for: URL.self) { urls, _ in
            intake.present(in: browser.filter)
            intake.add(urls)
            return true
        } isTargeted: { isDropping = $0 && !recorder.isRunning && !listener.isRunning }
        .overlay {
            if isDropping { DropArea(isTargeted: true) {}.ignoresSafeArea().allowsHitTesting(false).transition(.opacity) }
        }
        .animation(.smooth(duration: 0.25), value: isDropping)
        .onChange(of: browser.opened) { _, opened in if opened == nil { Task { await player.open(nil) } } }
        .sheet(isPresented: $intake.isPresented) { AddSheet() }
        .sheet(isPresented: $recorder.isAsking) { RecordSheet() }
        .sheet(isPresented: $listener.isAsking) { ListenSheet() }
        .sheet(isPresented: Binding { !exports.ids.isEmpty } set: { if !$0 { exports.ids = [] } }) {
            ExportSheet(items: library.items.filter { exports.ids.contains($0.id) && $0.state == .done })
        }
        .modifier(Questions(name: $name))
    }

    @ViewBuilder private var screen: some View {
        if recorder.isRunning {
            RecordingView()
        } else if listener.isRunning {
            ListenView()
        } else if let item = library.item(browser.opened) {
            DetailView(item: item).id(item.id)
        } else if library.items.isEmpty {
            WelcomeView()
        } else {
            LibraryView()
        }
    }
}

/// The small questions and messages of the app.
private struct Questions: ViewModifier {
    @Binding var name: String
    @Environment(Library.self) private var library
    @Environment(Browser.self) private var browser
    @Environment(Recorder.self) private var recorder
    @Environment(Listener.self) private var listener

    func body(content: Content) -> some View {
        let deleting = library.items.filter { browser.deleting.contains($0.id) }
        content
            .confirmationDialog(deleting.count == 1 ? "Delete “\(deleting[0].title)”?" : "Delete \(deleting.count) projects?",
                                isPresented: Binding { !browser.deleting.isEmpty } set: { if !$0 { browser.deleting = [] } }) {
                let ids = browser.deleting
                Button("Delete", role: .destructive) { browser.delete(ids, withRecordings: false) }
                if deleting.contains(where: { $0.kind == .recording }) {
                    Button("Delete with Its Sound", role: .destructive) { browser.delete(ids, withRecordings: true) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text(deleting.contains { $0.kind == .recording } ? "The recorded sound stays in Music › Murmur unless you delete it too." : "Your original files stay.")
            }
            .onChange(of: browser.naming) { _, naming in
                name = switch naming {
                case .item(let id): library.item(id)?.title ?? ""
                case .folder(let id): library.folders.first { $0.id == id }?.name ?? ""
                default: ""
                }
            }
            .alert(isNewFolder ? "New folder" : "Rename", isPresented: Binding { browser.naming != nil } set: { if !$0 { browser.naming = nil } }) {
                TextField("Name", text: $name)
                Button(isNewFolder ? "Create" : "Rename") { browser.name(name) }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Murmur", isPresented: Binding { library.message != nil } set: { if !$0 { library.message = nil } }) {
                Button("OK") {}
            } message: { Text(library.message ?? "") }
            .alert("The microphone isn’t recording", isPresented: Binding { recorder.error != nil } set: { if !$0 { recorder.error = nil } }) {
                Button("OK") {}
            } message: { Text(recorder.error ?? "") }
            .alert("Murmur can’t listen", isPresented: Binding { listener.error != nil } set: { if !$0 { listener.error = nil } }) {
                Button("OK") {}
            } message: { Text(listener.error ?? "") }
    }

    private var isNewFolder: Bool { if case .newFolder = browser.naming { true } else { false } }
}

/// Shown before the first project.
struct WelcomeView: View {
    @Environment(Recorder.self) private var recorder
    @Environment(Listener.self) private var listener
    @Environment(Intake.self) private var intake
    @Environment(\.accessibilityReduceMotion) private var isStill
    @State private var gathered = 0.0

    var body: some View {
        HStack(spacing: 30) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Murmur").font(.ui(64)).tracking(-1)
                Text("Speech into text, on this Mac.").font(.ui(21)).padding(.top, 8)
                HStack(spacing: 12) {
                    Button { intake.present(in: .all) } label: { Label("Add files", systemImage: "plus") }.buttonStyle(PrimaryButton())
                    Button { recorder.ask() } label: { Label("Record", systemImage: "mic") }.buttonStyle(SoftButton())
                    Button { listener.ask() } label: { Label("Listen", systemImage: "ear") }.buttonStyle(SoftButton())
                }
                .padding(.top, 28)
                FormatList().padding(.top, 40)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            MarkView(gathered: isStill ? 1 : gathered, color: .ink)
                .frame(maxWidth: 430, maxHeight: 560)
                .onAppear { withAnimation(.linear(duration: 3)) { gathered = 1 } }
        }
        .padding(.horizontal, 80)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { SkyView() }
    }
}
