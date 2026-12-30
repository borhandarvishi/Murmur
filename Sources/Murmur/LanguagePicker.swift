import SwiftUI
import MurmurCore

/// A few languages to click, and the rest behind "More".
struct LanguageChips: View {
    @Binding var language: String
    var allowsAutomatic = false
    @Environment(Preferences.self) private var preferences
    @State private var isPicking = false

    var body: some View {
        HStack(spacing: 8) {
            if allowsAutomatic { chip("Detect", Preferences.automatic) }
            ForEach(shown, id: \.self) { chip(LanguageCatalog.name($0), $0) }
            Button("More") { isPicking = true }
                .wordButton()
                .padding(.leading, 6)
                .popover(isPresented: $isPicking, arrowEdge: .bottom) {
                    LanguageList(selected: language) { code in
                        preferences.remember(code)
                        language = code
                        isPicking = false
                    }
                }
        }
    }

    private var shown: [String] {
        let recent = preferences.recentLanguages
        return language == Preferences.automatic || recent.contains(language) ? recent : [language] + recent.prefix(3)
    }

    private func chip(_ name: String, _ code: String) -> some View {
        Button(name) { language = code }
            .buttonStyle(ChipButton(isOn: language == code))
            .accessibilityAddTraits(language == code ? .isSelected : [])
    }
}

struct ChipButton: ButtonStyle {
    let isOn: Bool
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.ui(15))
            .lineLimit(1)
            .foregroundStyle(isOn ? Color.page : Color.ink)
            .padding(.horizontal, 12)
            .frame(height: 30)
            .background(isOn ? Color.ink : Color.ink.opacity(isHovered ? 0.12 : 0.06), in: .rect(cornerRadius: 3))
            .contentShape(.rect)
            .onHover { isHovered = $0 }
    }
}

/// All languages, with a search. The ones still to be downloaded say how big they are.
struct LanguageList: View {
    var selected: String?
    var onlyInstalled = false
    let pick: (String) -> Void
    @Environment(PackStore.self) private var packs
    @State private var search = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(spacing: 6) {
            SearchField(text: $search, prompt: "Language").focused($isFocused).padding(.horizontal, 16).padding(.top, 14)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(shown, id: \.self) { LanguageRow(code: $0, isSelected: $0 == selected, isInstalled: installed.contains($0), pick: pick) }
                }
                .padding(.horizontal, 8).padding(.bottom, 10)
            }
        }
        .frame(width: 290, height: 360)
        .background(Color.page)
        .foregroundStyle(Color.ink)
        .onAppear { isFocused = true }
    }

    private var installed: Set<String> { Set(packs.languages) }

    private var shown: [String] {
        let here = installed
        let all = LanguageCatalog.packs.flatMap(\.languages).filter { !onlyInstalled || here.contains($0) }.sorted {
            here.contains($0) != here.contains($1) ? here.contains($0) : LanguageCatalog.name($0) < LanguageCatalog.name($1)
        }
        return search.isEmpty ? all : all.filter {
            LanguageCatalog.name($0).localizedStandardContains(search) || LanguageCatalog.nativeName($0)?.localizedStandardContains(search) ?? false
        }
    }
}

private struct LanguageRow: View {
    let code: String
    let isSelected: Bool
    let isInstalled: Bool
    let pick: (String) -> Void
    @State private var isHovered = false

    var body: some View {
        Button { pick(code) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(LanguageCatalog.name(code)).font(.ui(15, bold: isSelected))
                Text(LanguageCatalog.nativeName(code) ?? "").font(.ui(13)).foregroundStyle(Color.inkFaint).lineLimit(1)
                Spacer(minLength: 0)
                if !isInstalled, let pack = LanguageCatalog.pack(for: code) {
                    Label("\(pack.megabytes) MB", systemImage: "arrow.down").font(.ui(13)).foregroundStyle(Color.inkFaint)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(isHovered ? Color.raised : .clear, in: .rect(cornerRadius: 3))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

/// Does something in a language, after downloading the language if it isn't here yet.
struct LanguageGate: View {
    /// nil or automatic: no particular one.
    let language: String?
    let title: String
    let action: () -> Void
    @Environment(PackStore.self) private var packs

    var body: some View {
        if let language, language != Preferences.automatic, let pack = LanguageCatalog.pack(for: language) {
            switch packs.statuses[pack.id] ?? .available {
            case .bundled, .installed: ready
            case .downloading(let progress):
                HStack(spacing: 14) {
                    Bar(value: progress).frame(width: 150)
                    Button("Stop") { packs.cancel(pack) }.wordButton()
                }
                .frame(height: 32)
            case .available:
                Button { packs.download(pack) } label: { Label("Get \(LanguageCatalog.name(language)), \(pack.megabytes) MB", systemImage: "arrow.down") }
                    .buttonStyle(PrimaryButton())
            case .failed(let reason):
                HStack(spacing: 14) {
                    Text(reason).font(.ui(14)).foregroundStyle(Color.alarm)
                    Button("Try again") { packs.download(pack) }.buttonStyle(PrimaryButton())
                }
            }
        } else {
            ready
        }
    }

    private var ready: some View { Button(title, action: action).buttonStyle(PrimaryButton()).keyboardShortcut(.defaultAction) }
}
