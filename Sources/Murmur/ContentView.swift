import SwiftUI
import MurmurCore

struct ContentView: View {
    @Environment(Library.self) private var library
    @Environment(Recorder.self) private var recorder
    @Environment(ExportRequest.self) private var exports
    @State private var isDropping = false

    var body: some View {
        HStack(spacing: 0) {
            SidebarView().frame(width: 280)
            Rectangle().fill(Color.hairline).frame(width: 1)
            detail.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.canvas)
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
        VStack(spacing: 18) {
            LogoView(size: 84, ink: .white)
            Text("Drop to transcribe").font(.system(size: 26, weight: .semibold)).foregroundStyle(.white)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.72))
        .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(LogoView.warm, lineWidth: 2).padding(14) }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .transition(.opacity)
    }
}

/// Shown before the first file.
struct WelcomeView: View {
    @Environment(Recorder.self) private var recorder
    @Environment(\.chooseMedia) private var chooseMedia

    var body: some View {
        VStack(spacing: 0) {
            LogoView(size: 116, ink: .ink)
            Text("Every word, written down.")
                .font(.system(size: 34, weight: .semibold))
                .tracking(-0.6)
                .padding(.top, 26)
            Text("Drop videos, audio or a whole folder anywhere in this window.\nIt all happens on your Mac.")
                .font(.system(size: 15))
                .foregroundStyle(Color.inkSoft)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .padding(.top, 10)
            HStack(spacing: 10) {
                Button("Add media") { chooseMedia() }.buttonStyle(PrimaryButton())
                Button("Record a meeting") { recorder.start() }.buttonStyle(SoftButton())
            }
            .padding(.top, 28)
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Shown while several files, or none, are selected.
struct SelectionView: View {
    @Environment(Library.self) private var library
    @Environment(ExportRequest.self) private var exports

    var body: some View {
        let items = library.selectedItems
        let done = items.filter { $0.state == .done }
        VStack(spacing: 0) {
            if items.isEmpty {
                Text("Select a file").font(.system(size: 15)).foregroundStyle(Color.inkSoft)
            } else {
                ZStack {
                    ForEach(Array(items.prefix(3).enumerated().reversed()), id: \.element.id) { index, item in
                        Thumbnail(url: item.url, width: 200)
                            .clipShape(.rect(cornerRadius: 14))
                            .shadow(color: .black.opacity(0.25), radius: 12, y: 6)
                            .rotationEffect(.degrees([0, -7, 7][index]))
                            .offset(x: [0, -34, 34][index], y: [0, 6, 6][index])
                    }
                }
                Text("\(files(items.count)) selected").font(.system(size: 26, weight: .semibold)).tracking(-0.4).padding(.top, 34)
                Text(done.isEmpty ? "None of them is ready yet." : "\(done.count) ready, \(clock(done.reduce(0) { $0 + $1.duration })) in total")
                    .font(.system(size: 14)).foregroundStyle(Color.inkSoft).padding(.top, 6)
                HStack(spacing: 10) {
                    Button("Export…") { exports.ids = library.selection }.buttonStyle(PrimaryButton())
                    Button("Copy with times") { library.copy(done, timed: true) }.buttonStyle(SoftButton())
                    Button("Copy text") { library.copy(done, timed: false) }.buttonStyle(SoftButton())
                }
                .disabled(done.isEmpty)
                .padding(.top, 24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
