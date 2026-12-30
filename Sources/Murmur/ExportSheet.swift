import SwiftUI
import MurmurCore

struct ExportSheet: View {
    let items: [MediaItem]
    @Environment(Library.self) private var library
    @Environment(Preferences.self) private var preferences
    @Environment(\.dismiss) private var dismiss
    @State private var isCombined = false
    @State private var isTimed = true
    @State private var conflicts: [Exporter.Plan]?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Export").font(.ui(30))
                Text(items.count == 1 ? items[0].name : "\(files(items.count)), each named after its video or audio")
                    .font(.ui(15)).foregroundStyle(Color.inkSoft).lineLimit(1).truncationMode(.middle)
            }
            if items.count > 1 {
                Picker("Layout", selection: $isCombined) {
                    Text("Separate files").tag(false)
                    Text("One text file").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            if isCombined {
                Toggle("Write the time before each line", isOn: $isTimed)
            } else {
                FormatPicker()
                FolderPicker()
            }
            if let error { Text(error).font(.ui(15)).foregroundStyle(Color.alarm) }
            HStack(spacing: 10) {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(SoftButton()).keyboardShortcut(.cancelAction)
                Button("Export") { save() }
                    .buttonStyle(PrimaryButton())
                    .keyboardShortcut(.defaultAction)
                    .disabled(!isCombined && preferences.formats.isEmpty)
            }
        }
        .padding(26)
        .frame(width: 500)
        .background(Color.page)
        .foregroundStyle(Color.ink)
        .confirmationDialog("Some of these files already exist", isPresented: Binding { conflicts != nil } set: { if !$0 { conflicts = nil } }) {
            Button("Keep Both") { if let conflicts { write(conflicts, replace: false) } }
            Button("Replace", role: .destructive) { if let conflicts { write(conflicts, replace: true) } }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func save() {
        let sources = library.sources(items)
        if isCombined { return saveCombined(sources) }
        let plans = Exporter.plan(sources, formats: preferences.sortedFormats, destination: preferences.exportFolder)
        if plans.contains(where: { FileManager.default.fileExists(atPath: $0.url.path) }) { conflicts = plans } else { write(plans, replace: false) }
    }

    private func write(_ plans: [Exporter.Plan], replace: Bool) {
        do {
            let files = try Exporter.write(plans, replace: replace)
            dismiss()
            // One window is helpful; one for each of fifty folders is not.
            if let folder = files.first?.deletingLastPathComponent() {
                NSWorkspace.shared.activateFileViewerSelecting(files.filter { $0.deletingLastPathComponent() == folder })
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func saveCombined(_ sources: [ExportSource]) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "Transcripts.txt"
        panel.allowedContentTypes = [.plainText]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(Exporter.combined(sources, timed: isTimed).utf8).write(to: url, options: .atomic)
            dismiss()
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct FormatPicker: View {
    @Environment(Preferences.self) private var preferences

    var body: some View {
        let isFull = preferences.formats.count == ExportFormat.allCases.count
        VStack(spacing: 0) {
            HStack {
                Text("Formats").font(.ui(13)).foregroundStyle(Color.inkSoft)
                Spacer()
                Button(isFull ? "Select none" : "Select all") { preferences.formats = isFull ? [] : Set(ExportFormat.allCases) }
                    .wordButton(14)
            }
            .padding(.bottom, 4)
            ForEach(ExportFormat.allCases) { format in
                Toggle(isOn: Binding { preferences.formats.contains(format) } set: { isOn in
                    if isOn { preferences.formats.insert(format) } else { preferences.formats.remove(format) }
                }) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(format.title).font(.ui(16))
                        Spacer(minLength: 16)
                        Text(purpose(format)).font(.ui(14)).foregroundStyle(Color.inkSoft)
                    }
                    .padding(.leading, 6)
                    .padding(.vertical, 8)
                    .contentShape(.rect)
                }
                .toggleStyle(.checkbox)
                .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline).frame(height: 1) }
            }
        }
    }

    private func purpose(_ format: ExportFormat) -> String {
        switch format {
        case .timedText: "To read, with the time of each line"
        case .text: "To read or paste somewhere"
        case .srt: "For YouTube, editors and players"
        case .vtt: "For video on web pages"
        case .csv: "For Excel and Numbers"
        case .json: "For programs"
        }
    }
}

/// Where exports go: beside each media file, or one folder.
struct FolderPicker: View {
    @Environment(Preferences.self) private var preferences

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Save to").font(.ui(13)).foregroundStyle(Color.inkSoft)
                Text(preferences.exportFolder?.lastPathComponent ?? "Next to each original").font(.ui(16)).lineLimit(1)
            }
            .help(preferences.exportFolder?.path ?? "")
            Spacer()
            if preferences.exportFolder != nil { Button("Reset") { preferences.exportFolder = nil }.wordButton() }
            Button("Choose…") {
                let panel = NSOpenPanel()
                panel.canChooseDirectories = true
                panel.canChooseFiles = false
                panel.canCreateDirectories = true
                panel.prompt = "Choose"
                if panel.runModal() == .OK { preferences.exportFolder = panel.url }
            }
            .wordButton()
        }
    }
}
