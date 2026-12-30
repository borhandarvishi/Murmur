import SwiftUI
import MurmurCore

/// Files come in here: dropped or chosen, looked over, and then started.
struct AddSheet: View {
    @Environment(Intake.self) private var intake
    @Environment(Library.self) private var library
    @Environment(Browser.self) private var browser
    @Environment(Preferences.self) private var preferences
    @State private var isTargeted = false

    var body: some View {
        @Bindable var preferences = preferences
        @Bindable var intake = intake
        VStack(spacing: 0) {
            DropArea(isTargeted: isTargeted, isSmall: !intake.files.isEmpty) { choose() }
                .frame(height: intake.files.isEmpty ? 330 : 120)
            if !intake.files.isEmpty || !intake.rejected.isEmpty {
                VStack(alignment: .leading, spacing: 22) {
                    list
                    if !intake.files.isEmpty {
                        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 20, verticalSpacing: 14) {
                            GridRow {
                                label("Language")
                                LanguageChips(language: $preferences.language, allowsAutomatic: true)
                            }
                            GridRow {
                                label("Folder")
                                FolderMenu(destination: $intake.destination, origins: intake.origins)
                            }
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 18)
            }
            HStack(spacing: 12) {
                Spacer()
                Button("Cancel") { intake.isPresented = false }.buttonStyle(SoftButton()).keyboardShortcut(.cancelAction)
                if !intake.new.isEmpty {
                    LanguageGate(language: preferences.language, title: "Transcribe \(files(intake.new.count))", action: start)
                }
            }
            .padding(28)
        }
        .frame(width: 640)
        .background(Color.page)
        .foregroundStyle(Color.ink)
        .dropDestination(for: URL.self) { urls, _ in
            intake.add(urls)
            return true
        } isTargeted: { isTargeted = $0 }
        .animation(.smooth(duration: 0.35), value: intake.files.isEmpty)
    }

    private func label(_ text: String) -> some View { Text(text).font(.ui(15)).foregroundStyle(Color.inkSoft) }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(intake.files) { file in
                    HStack(spacing: 12) {
                        Image(systemName: MediaScanner.isVideo(file.media.url) ? "film" : "waveform").font(.system(size: 13)).frame(width: 20)
                        Text(file.media.url.lastPathComponent).lineLimit(1).truncationMode(.middle)
                        if let folder = file.media.folder { Text(folder).foregroundStyle(Color.inkFaint).lineLimit(1) }
                        Spacer(minLength: 0)
                        Text(file.isKnown ? "Already here" : file.size.formatted(.byteCount(style: .file).locale(Locale(identifier: "en"))))
                            .foregroundStyle(Color.inkFaint)
                        Button("Remove", systemImage: "xmark") { intake.remove(file) }
                            .labelStyle(.iconOnly).buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(Color.inkSoft)
                    }
                    .opacity(file.isKnown ? 0.55 : 1)
                    .frame(height: 32)
                    .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: 1) }
                }
                ForEach(intake.rejected, id: \.self) { name in
                    HStack(spacing: 12) {
                        Image(systemName: "nosign").font(.system(size: 13)).frame(width: 20)
                        Text(name).lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                        Text("Not video or audio")
                    }
                    .foregroundStyle(Color.alarm)
                    .frame(height: 32)
                }
            }
            .font(.ui(15))
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(Double(intake.files.count + intake.rejected.count) * 32, 224))
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.prompt = "Add"
        if panel.runModal() == .OK { intake.add(panel.urls) }
    }

    private func start() {
        let new = intake.start(language: preferences.language)
        browser.query = ""
        if new.count == 1 { browser.open(new[0]) } else {
            browser.close()
            let places = Set(new.map(\.place))
            browser.filter = places.count == 1 ? places.first!.map { .folder($0) } ?? .all : .all
        }
    }
}

/// Birds all over the sky, which gather into the mark when files are held above them.
struct DropArea: View {
    let isTargeted: Bool
    var isSmall = false
    let choose: () -> Void

    var body: some View {
        ZStack {
            SkyView()
            MarkView(gathered: isTargeted ? 1 : 0.2, color: .ink.opacity(isTargeted ? 1 : 0.2))
                .padding(.vertical, isSmall ? 6 : 24)
                .animation(.smooth(duration: 0.9), value: isTargeted)
            if !isTargeted {
                if isSmall {
                    HStack(spacing: 16) {
                        Text("Drop more here").font(.ui(20))
                        Button("Choose files", action: choose).buttonStyle(SoftButton())
                    }
                } else {
                    VStack(spacing: 16) {
                        Text("Drop files or folders here").font(.ui(28))
                        Button("Choose files", action: choose).buttonStyle(PrimaryButton())
                        FormatList().padding(.top, 22)
                    }
                }
            }
        }
        .clipped()
    }
}

/// What can be added, at a glance.
struct FormatList: View {
    var body: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 8) {
            row("film", "Video", MediaScanner.videoFormats)
            row("waveform", "Audio", MediaScanner.audioFormats)
        }
        .font(.ui(15))
    }

    private func row(_ symbol: String, _ name: String, _ formats: [String]) -> some View {
        GridRow {
            Label(name, systemImage: symbol)
            HStack(spacing: 10) {
                ForEach(formats, id: \.self) { format in
                    let isReadable = MediaScanner.canRead(format)
                    Text(format).opacity(isReadable ? 1 : 0.45).help(isReadable ? "" : "Needs FFmpeg on this Mac")
                }
            }
        }
    }
}

struct FolderMenu: View {
    @Binding var destination: Library.Destination
    /// Folders on disk that the files came in.
    var origins: [String] = []
    @Environment(Library.self) private var library
    @State private var isNaming = false
    @State private var name = ""

    var body: some View {
        Menu {
            Picker("Folder", selection: $destination) {
                Text("None").tag(Library.Destination.none)
                if !origins.isEmpty { Text(origins.joined(separator: ", ")).tag(Library.Destination.original) }
                ForEach(library.folders.filter { !origins.contains($0.name) }) { Text($0.name).tag(Library.Destination.folder($0.id)) }
                if case .new(let name) = destination { Text(name).tag(destination) }
            }
            .pickerStyle(.inline).labelsHidden()
            Divider()
            Button("New Folder…") { (name, isNaming) = ("", true) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "folder").font(.system(size: 13))
                Text(title).lineLimit(1)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }
        }
        .menuStyle(.button).buttonStyle(WordButton()).menuIndicator(.hidden).fixedSize()
        .alert("New folder", isPresented: $isNaming) {
            TextField("Name", text: $name)
            Button("Create") {
                let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty { destination = .new(name) }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private var title: String {
        switch destination {
        case .none: "None"
        case .original: origins.joined(separator: ", ")
        case .new(let name): name
        case .folder(let id): library.folders.first { $0.id == id }?.name ?? "None"
        }
    }
}
