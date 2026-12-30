import SwiftUI
import MurmurCore

struct ContentView: View {
    @Environment(Library.self) private var library
    @Environment(Recorder.self) private var recorder
    @Environment(ExportRequest.self) private var exports
    @State private var isDropping = false

    var body: some View {
        GeometryReader { window in
            let sky = PageLayout.skyHeight(in: window.size.height)
            ZStack(alignment: .topLeading) {
                detail.frame(maxWidth: .infinity, maxHeight: .infinity)
                if recorder.phase == .idle, !library.items.isEmpty {
                    IndexView()
                        .frame(width: PageLayout.index)
                        .padding(.top, sky)
                        .padding(.leading, PageLayout.margin)
                }
            }
            .environment(\.skyHeight, sky)
        }
        .background(Color.page)
        .foregroundStyle(Color.ink)
        .ignoresSafeArea()
        .dropDestination(for: URL.self) { urls, _ in
            library.add(urls)
            return true
        } isTargeted: { isDropping = $0 }
        .overlay { if isDropping { DropHint() } }
        .animation(.smooth(duration: 0.18), value: isDropping)
        .sheet(isPresented: Binding { !exports.ids.isEmpty } set: { if !$0 { exports.ids = [] } }) {
            ExportSheet(items: library.items.filter { exports.ids.contains($0.id) && $0.state == .done })
        }
        .alert("Murmur", isPresented: Binding { library.message != nil } set: { if !$0 { library.message = nil } }) {
            Button("OK") {}
        } message: { Text(library.message ?? "") }
        .alert("Recording didn’t start", isPresented: Binding { recorder.error != nil } set: { if !$0 { recorder.error = nil } }) {
            Button("OK") {}
        } message: { Text(recorder.error ?? "") }
    }

    @ViewBuilder private var detail: some View {
        if recorder.phase != .idle {
            RecordingView()
        } else if library.items.isEmpty {
            WelcomeView()
        } else if library.selection.count == 1, let item = library.selectedItems.first {
            DetailView(item: item).id(item.id)
        } else {
            SelectionView()
        }
    }
}

private struct DropHint: View {
    var body: some View {
        VStack(spacing: 20) {
            CommaView(height: 110)
            Text("Let go, and it will be written down").font(.ui(28))
        }
        .foregroundStyle(Color.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.page.opacity(0.94))
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}

/// Shown before the first file.
struct WelcomeView: View {
    @Environment(Recorder.self) private var recorder
    @Environment(\.chooseMedia) private var chooseMedia
    @Environment(\.accessibilityReduceMotion) private var isStill
    @State private var opened = Date.now
    @State private var isGathering = true

    private static let gathering = 3.2

    var body: some View {
        HStack(spacing: 30) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Murmur").font(.ui(64)).tracking(-1)
                Text("Turns what people say into text you can read, search and keep. Drop a video, a recording or a whole folder anywhere in this window.")
                    .font(.ui(19)).lineSpacing(5).frame(maxWidth: 430, alignment: .leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 14)
                HStack(spacing: 12) {
                    Button("Choose files") { chooseMedia() }.buttonStyle(PrimaryButton())
                    Button("Record a meeting") { recorder.start() }.buttonStyle(SoftButton())
                }
                .padding(.top, 30)
                HStack(spacing: 18) {
                    Text("Nothing leaves this Mac.")
                    SettingsLink { Text("Settings") }.buttonStyle(WordButton())
                }
                .font(.ui(15))
                .padding(.top, 34)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            TimelineView(.animation(minimumInterval: 1 / 30, paused: !isGathering)) { moment in
                let part = min(moment.date.timeIntervalSince(opened) / Self.gathering, 1)
                MarkView(gathered: isStill || !isGathering ? 1 : part, color: .ink)
            }
            .frame(maxWidth: 430, maxHeight: 560)
        }
        .padding(.horizontal, 80)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { SkyView() }
        .task {
            try? await Task.sleep(for: .seconds(Self.gathering))
            isGathering = false
        }
    }
}

/// Shown while several files, or none, are selected.
struct SelectionView: View {
    @Environment(Library.self) private var library
    @Environment(ExportRequest.self) private var exports

    var body: some View {
        let items = library.selectedItems
        let done = items.filter { $0.state == .done }
        Page(title: items.isEmpty ? "Murmur" : "\(files(items.count)) selected") {
            if !items.isEmpty { Text(done.isEmpty ? "None is ready yet" : "\(done.count) ready, \(clock(done.reduce(0) { $0 + $1.duration })) in total") }
        } actions: {
            if !items.isEmpty {
                Menu("Copy") {
                    Button("With Times") { library.copy(done, timed: true) }
                    Button("Text Only") { library.copy(done, timed: false) }
                }
                .menuStyle(.button).buttonStyle(WordButton()).menuIndicator(.hidden).fixedSize().disabled(done.isEmpty)
                Button("Export") { exports.ids = library.selection }.buttonStyle(PrimaryButton()).disabled(done.isEmpty)
            }
        } sound: {
            FlockGroup(recordings: done.prefix(12).compactMap { $0.transcript?.waveform })
        } content: {
            if items.isEmpty {
                Notice(title: "Pick a file", detail: "Hold Command or Shift to pick several and export them together.") {}
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(items) { item in
                            HStack(alignment: .firstTextBaseline) {
                                Text(item.title).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 20)
                                Text(item.state == .done ? clock(item.duration) : "Not ready").foregroundStyle(Color.inkSoft)
                            }
                            .font(.ui(17))
                            .padding(.vertical, 10)
                            .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: 1) }
                        }
                    }
                    .padding(.leading, 28)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.never)
            }
        }
    }
}
