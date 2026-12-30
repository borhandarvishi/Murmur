import SwiftUI
import MurmurCore

struct SettingsView: View {
    @Environment(Preferences.self) private var preferences

    var body: some View {
        @Bindable var preferences = preferences
        TabView(selection: $preferences.settingsTab) {
            Tab("General", systemImage: "gearshape", value: "general") { GeneralSettings() }
            Tab("Languages", systemImage: "globe", value: "languages") { LanguageSettings() }
        }
        .frame(width: 560, height: 600)
    }
}

private struct GeneralSettings: View {
    @Environment(Preferences.self) private var preferences
    @Environment(PackStore.self) private var packs

    var body: some View {
        @Bindable var preferences = preferences
        Form {
            Section("Language") {
                Picker("New files", selection: $preferences.language) {
                    Text("Detect automatically").tag(Preferences.automatic)
                    Divider()
                    languages
                }
                Picker("Recordings", selection: $preferences.recordingLanguage) { languages }
            }
            Section {
                TextField("Names and terms", text: $preferences.vocabulary, prompt: Text("Murmur, Ada, Kubernetes"), axis: .vertical)
                    .lineLimit(2...5)
                    .labelsHidden()
            } header: {
                Text("Names and terms")
            } footer: {
                note("People, companies and words that come up a lot. Murmur is then more likely to spell them right.")
            }
            Section {
                Picker("Speed", selection: $preferences.power) {
                    ForEach(Power.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            } footer: {
                note(preferences.power.explanation)
            }
            Section("Automatic export") {
                Toggle("Export each file as soon as it’s ready", isOn: $preferences.autoExport)
                if preferences.autoExport {
                    FormatPicker()
                    FolderPicker()
                }
            }
        }
        .formStyle(.grouped)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.system(size: 12)).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
    }

    private var languages: some View {
        ForEach(packs.languages, id: \.self) { Text(LanguageCatalog.name($0)).tag($0) }
    }
}

private struct LanguageSettings: View {
    @Environment(PackStore.self) private var packs
    @State private var search = ""

    var body: some View {
        VStack(spacing: 0) {
            SearchField(text: $search, prompt: "Find a language").padding(.horizontal, 20).padding(.vertical, 14)
            ScrollView {
                LazyVStack(spacing: 8) {
                    ForEach(shown) { PackRow(pack: $0) }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
        }
    }

    private var shown: [LanguagePack] {
        search.isEmpty ? LanguageCatalog.packs : LanguageCatalog.packs.filter { pack in
            pack.name.localizedStandardContains(search)
                || pack.languages.contains { LanguageCatalog.nativeName($0)?.localizedStandardContains(search) ?? false }
        }
    }
}

private struct PackRow: View {
    let pack: LanguagePack
    @Environment(PackStore.self) private var packs

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(pack.name).font(.system(size: 14, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                Text(detail).font(.system(size: 12)).foregroundStyle(isFailed ? Color.accent : Color.inkSoft)
            }
            Spacer(minLength: 0)
            switch packs.statuses[pack.id] ?? .available {
            case .bundled:
                Text("Included").font(.system(size: 12)).foregroundStyle(Color.inkSoft)
            case .installed:
                Button("Remove") { packs.remove(pack) }.buttonStyle(SoftButton())
            case .downloading(let progress):
                Bar(value: progress).frame(width: 90)
                Button("Cancel", systemImage: "xmark") { packs.cancel(pack) }.buttonStyle(IconButton(size: 26))
            case .available:
                Button("Get") { packs.download(pack) }.buttonStyle(SoftButton())
            case .failed:
                Button("Try again") { packs.download(pack) }.buttonStyle(SoftButton())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.sidebar, in: .rect(cornerRadius: 14))
        .foregroundStyle(Color.ink)
    }

    private var isFailed: Bool { if case .failed = packs.statuses[pack.id] { true } else { false } }

    private var detail: String {
        if case .failed(let reason) = packs.statuses[pack.id] { return reason }
        var seen: Set<String> = []
        let native = pack.languages.compactMap(LanguageCatalog.nativeName).filter { seen.insert($0).inserted }
        return "\(pack.megabytes) MB  ·  \(native.joined(separator: ", "))"
    }
}
