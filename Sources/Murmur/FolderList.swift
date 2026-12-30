import SwiftUI
import MurmurCore

/// The parts of the library. Projects can be dragged onto a folder.
struct FolderList: View {
    @Environment(Library.self) private var library
    @Environment(Browser.self) private var browser
    @Environment(Preferences.self) private var preferences
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    FolderRow(name: "All projects", filter: .all)
                    if browser.count(.active) > 0 { FolderRow(name: "In progress", filter: .active) }
                    if browser.count(.attention) > 0 { FolderRow(name: "Needs attention", filter: .attention) }
                    HStack {
                        Text("Folders").foregroundStyle(Color.inkFaint)
                        Spacer()
                        Button("New folder", systemImage: "plus") { browser.naming = .newFolder([]) }
                            .buttonStyle(IconButton(symbol: 13, side: 30)).help("New folder").padding(.trailing, -9)
                    }
                    .font(.ui(14))
                    .padding(.top, 12)
                    ForEach(library.folders) { folder in
                        FolderRow(name: folder.name, filter: .folder(folder.id))
                            .contextMenu {
                                Button("Rename…") { browser.naming = .folder(folder.id) }
                                Button("Remove Folder") {
                                    if browser.filter == .folder(folder.id) { browser.filter = .all }
                                    library.removeFolder(folder.id)
                                }
                            }
                    }
                }
                .padding(.leading, 18)  // room for the comma
                .padding(.trailing, 9)
            }
            .padding(.leading, -18)
            .padding(.trailing, -9)
            .scrollIndicators(.never)
            QueueLine().padding(.bottom, 14)
            HStack(spacing: 18) {
                SettingsLink { Text("Settings") }.wordButton()
                Spacer()
                Button(colorScheme == .dark ? "Sunrise" : "Sunset", systemImage: colorScheme == .dark ? "sunrise" : "sunset") {
                    preferences.look = colorScheme == .dark ? .light : .dark
                }
                .buttonStyle(IconButton(symbol: 15)).padding(.trailing, -8).padding(.vertical, -6)
                .help(colorScheme == .dark ? "Sunrise" : "Sunset")
            }
            .padding(.bottom, 22)
        }
    }
}

private struct FolderRow: View {
    let name: String
    let filter: Browser.Filter
    @Environment(Library.self) private var library
    @Environment(Browser.self) private var browser
    @State private var isHovered = false
    @State private var isTargeted = false

    var body: some View {
        let isSelected = browser.filter == filter
        Button { browser.filter = filter } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(name).font(.ui(16, bold: isSelected)).lineLimit(1).truncationMode(.middle)
                    .foregroundStyle(isSelected || isHovered ? Color.ink : Color.inkSoft)
                Spacer(minLength: 0)
                Text("\(browser.count(filter))").font(.ui(14))
                    .foregroundStyle(filter == .attention ? Color.alarm : Color.inkFaint)
            }
            .padding(.vertical, 6)
            .overlay(alignment: .leading) {
                if isSelected { CommaView(height: 15).foregroundStyle(Color.ink).offset(x: -16) }
            }
            .padding(.horizontal, 8)
            .background(isTargeted ? Color.marker : isHovered && !isSelected ? Color.ink.opacity(0.05) : .clear, in: .rect(cornerRadius: 3))
            .contentShape(.rect)
            .padding(.horizontal, -8)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .onHover { isHovered = $0 }
        .dropDestination(for: String.self) { texts, _ in
            let ids = Set(texts.flatMap { $0.split(separator: ",") }.compactMap { UUID(uuidString: String($0)) })
            guard !ids.isEmpty else { return false }
            switch filter {
            case .folder(let id): library.move(ids, to: id)
            case .all: library.move(ids, to: nil)
            default: return false
            }
            return true
        } isTargeted: { isTargeted = $0 && (filter == .all || { if case .folder = filter { true } else { false } }()) }
    }
}

/// How far the whole queue is.
private struct QueueLine: View {
    @Environment(Library.self) private var library

    var body: some View {
        if library.isWorking || library.hasWaiting {
            let working = library.items.filter { $0.state == .working }, waiting = library.items.count { $0.state == .waiting }
            VStack(alignment: .leading, spacing: 8) {
                Bar(value: working.reduce(0) { $0 + $1.progress } / Double(max(working.count + waiting, 1)))
                HStack(alignment: .firstTextBaseline) {
                    Text(library.isPaused && working.isEmpty ? "Paused, \(waiting) left" : "\(working.count + waiting) left").foregroundStyle(Color.inkSoft)
                    Spacer()
                    if waiting > 0 {
                        Button(library.isPaused ? "Continue" : "Pause") { library.isPaused ? library.resume() : library.pause() }
                            .wordButton(14)
                    }
                }
                .font(.ui(14))
            }
        }
    }
}
