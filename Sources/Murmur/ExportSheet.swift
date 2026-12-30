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
                Text("Export").font(.system(size: 22, weight: .semibold)).tracking(-0.3)
                Text(items.count == 1 ? items[0].name : "\(files(items.count)), each named after its video or audio")
                    .font(.system(size: 13)).foregroundStyle(Color.inkSoft).lineLimit(1).truncationMode(.middle)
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
            if let error { Text(error).font(.system(size: 13)).foregroundStyle(Color.accent) }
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
        .background(Color.canvas)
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
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
            ForEach(ExportFormat.allCases) { format in
                let isOn = preferences.formats.contains(format)
                Button {
                    if isOn { preferences.formats.remove(format) } else { preferences.formats.insert(format) }
                } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: symbol(format)).font(.system(size: 17, weight: .medium))
                            Spacer()
                            Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.system(size: 15))
                                .foregroundStyle(isOn ? Color.accent : Color.inkFaint)
                        }
                        VStack(alignment: .leading, spacing: 1) {
                            Text(format.title).font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                            Text(".\(format.suffix)").font(.system(size: 11)).foregroundStyle(Color.inkSoft)
                        }
                    }
                    .padding(12)
                    .background(isOn ? Color.accent.opacity(0.12) : Color.raised, in: .rect(cornerRadius: 13))
                    .overlay { RoundedRectangle(cornerRadius: 13).strokeBorder(isOn ? Color.accent.opacity(0.7) : .clear, lineWidth: 1.5) }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    private func symbol(_ format: ExportFormat) -> String {
        switch format {
        case .timedText: "text.line.first.and.arrowtriangle.forward"
        case .text: "text.alignleft"
        case .srt: "captions.bubble"
        case .vtt: "globe"
        case .csv: "tablecells"
        case .json: "curlybraces"
        }
    }
}

/// Where exports go: beside each media file, or one folder.
struct FolderPicker: View {
    @Environment(Preferences.self) private var preferences

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "folder").foregroundStyle(Color.inkSoft)
            VStack(alignment: .leading, spacing: 1) {
                Text("Save to").font(.system(size: 11)).foregroundStyle(Color.inkSoft)
                Text(preferences.exportFolder?.lastPathComponent ?? "Next to each original").font(.system(size: 13, weight: .medium)).lineLimit(1)
            }
            .help(preferences.exportFolder?.path ?? "")
            Spacer()
            if preferences.exportFolder != nil { Button("Reset") { preferences.exportFolder = nil }.buttonStyle(.borderless) }
            Button("Choose…") {
                let panel = NSOpenPanel()
                panel.canChooseDirectories = true
                panel.canChooseFiles = false
                panel.canCreateDirectories = true
                panel.prompt = "Choose"
                if panel.runModal() == .OK { preferences.exportFolder = panel.url }
            }
            .buttonStyle(.borderless)
        }
    }
}
