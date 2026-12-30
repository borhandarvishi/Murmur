import SwiftUI
import MurmurCore

/// Every project, a page at a time.
struct LibraryView: View {
    @Environment(Library.self) private var library
    @Environment(Browser.self) private var browser
    @Environment(Recorder.self) private var recorder
    @Environment(Listener.self) private var listener
    @Environment(Intake.self) private var intake
    @FocusState private var isListFocused: Bool

    var body: some View {
        @Bindable var browser = browser
        let items = browser.items
        let paging = browser.paging(items.count)
        let shown = Array(items[paging.range])
        Page(title: title, skyShare: 0.3) {
        } facts: {
        } actions: {
            SearchField(text: $browser.query, prompt: "Search names and texts").frame(width: 210)
            Button { listener.ask() } label: { Label("Listen", systemImage: "ear") }.buttonStyle(SoftButton())
                .help("Show what plays on this Mac as text")
            Button { recorder.ask() } label: { Label("Record", systemImage: "mic") }.buttonStyle(SoftButton())
            Button { intake.present(in: browser.filter) } label: { Label("Add files", systemImage: "plus") }.buttonStyle(PrimaryButton())
        } sound: {
            LibrarySky(items: Array(shown.prefix(20)))
        } content: {
            HStack(alignment: .top, spacing: 44) {
                FolderList().frame(width: 200)
                VStack(spacing: 0) {
                    if items.isEmpty {
                        empty
                    } else {
                        if browser.selection.isEmpty { ColumnTitles(shown: shown) } else { SelectionBar(shown: shown, all: items) }
                        Rectangle().fill(Color.hairline).frame(height: 1)
                        rows(shown)
                        PagingBar(paging: paging)
                    }
                }
            }
            .padding(.top, 4)
        }
        .task(id: browser.query) { await browser.search() }
    }

    private var title: String {
        switch browser.filter {
        case .all: "All projects"
        case .active: "In progress"
        case .attention: "Needs attention"
        case .folder(let id): library.folders.first { $0.id == id }?.name ?? ""
        }
    }

    @ViewBuilder private var empty: some View {
        if !browser.query.isEmpty {
            Notice(title: "Nothing found") { Button("Clear search") { browser.query = "" }.buttonStyle(SoftButton()) }
        } else {
            Notice(title: "Nothing here yet") {
                Button("Add files") { intake.present(in: browser.filter) }.buttonStyle(SoftButton())
            }
        }
    }

    private func rows(_ shown: [MediaItem]) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(shown) { item in ProjectRow(item: item) { click(item, in: shown) } }
            }
        }
        .scrollIndicators(.never)
        .focusable()
        .focusEffectDisabled()
        .focused($isListFocused)
        .onDeleteCommand { browser.deleting = browser.selection }
        .onExitCommand { browser.selection = [] }
        .onKeyPress("a", phases: .down) { press in
            guard press.modifiers == .command else { return .ignored }
            browser.selectAll()
            return .handled
        }
        .onAppear { isListFocused = true }
    }

    /// Opens a project. With Command or Shift, and once one is picked, it picks instead.
    private func click(_ item: MediaItem, in shown: [MediaItem]) {
        isListFocused = true
        let keys = NSEvent.modifierFlags
        if keys.contains(.shift), let to = shown.firstIndex(where: { $0.id == item.id }),
           let from = shown.firstIndex(where: { browser.selection.contains($0.id) }) {
            browser.selection.formUnion(shown[min(from, to)...max(from, to)].map(\.id))
        } else if keys.contains(.command) || keys.contains(.shift) || !browser.selection.isEmpty {
            browser.toggle(item)
        } else {
            browser.open(item)
        }
    }
}

extension Browser {
    func toggle(_ item: MediaItem) {
        if selection.remove(item.id) == nil { selection.insert(item.id) }
    }

    /// Everything in the folder or search, on every page.
    func selectAll() { selection.formUnion(items.map(\.id)) }
}

private enum Width {
    static let language = 92.0, length = 64.0, added = 92.0, actions = 80.0
    /// Between the content of a row and its ends.
    static let edge = 12.0
    static let header = 36.0
}

/// The checkbox above the list: all of this page, some of it, or none.
private struct PageCheckbox: View {
    let shown: [MediaItem]
    @Environment(Browser.self) private var browser

    var body: some View {
        let ids = Set(shown.map(\.id)), isFull = ids.isSubset(of: browser.selection)
        Button("Select this page", systemImage: isFull ? "checkmark.square.fill" : browser.selection.isEmpty ? "square" : "minus.square") {
            if isFull { browser.selection.subtract(ids) } else { browser.selection.formUnion(ids) }
        }
        .buttonStyle(IconButton(symbol: 16, side: 36))
        .frame(width: 20)
        .help("Select this page")
    }
}

private struct ColumnTitles: View {
    let shown: [MediaItem]
    @Environment(Browser.self) private var browser

    var body: some View {
        HStack(spacing: 14) {
            PageCheckbox(shown: shown)
            title("Name", .name).frame(maxWidth: .infinity, alignment: .leading)
            Text("Language").frame(width: Width.language, alignment: .leading)
            title("Length", .length).frame(width: Width.length, alignment: .trailing)
            title("Added", .added).frame(width: Width.added, alignment: .trailing)
            Color.clear.frame(width: Width.actions, height: 1)
        }
        .font(.ui(14))
        .foregroundStyle(Color.inkFaint)
        .padding(.leading, Width.edge)
        .padding(.trailing, 6)
        .frame(height: Width.header)
    }

    private func title(_ name: String, _ column: Browser.Column) -> some View {
        Button { browser.sort(by: column) } label: {
            HStack(spacing: 4) {
                Text(name)
                if browser.column == column {
                    Image(systemName: browser.isAscending ? "chevron.up" : "chevron.down").font(.system(size: 8, weight: .bold))
                }
            }
            .frame(height: Width.header)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }
}

/// What can be done with the selected projects.
private struct SelectionBar: View {
    let shown: [MediaItem]
    /// Everything in this folder or search, on every page.
    let all: [MediaItem]
    @Environment(Library.self) private var library
    @Environment(Browser.self) private var browser
    @Environment(ExportRequest.self) private var exports

    var body: some View {
        let items = library.items.filter { browser.selection.contains($0.id) }
        let done = items.filter { $0.state == .done }
        HStack(spacing: 8) {
            PageCheckbox(shown: shown).padding(.trailing, 6)
            Text("\(items.count) selected").font(.ui(15, bold: true)).fixedSize().padding(.trailing, 12)
            if !all.allSatisfy({ browser.selection.contains($0.id) }) {
                Button("Select all") { browser.selectAll() }.wordButton().fixedSize()
            }
            Spacer(minLength: 8)
            Menu("Move to") { MoveMenu(ids: browser.selection) }.menuStyle(.button).menuIndicator(.hidden).fixedSize()
            Group {
                Menu("Copy") {
                    Button("With Times") { library.copy(done, timed: true) }
                    Button("Text Only") { library.copy(done, timed: false) }
                }
                .menuStyle(.button).menuIndicator(.hidden).fixedSize()
                Button("Export") { exports.ids = browser.selection }.fixedSize()
            }
            .disabled(done.isEmpty)
            .opacity(done.isEmpty ? 0.4 : 1)
            Button("Delete") { browser.deleting = browser.selection }.fixedSize()
            Button("Clear selection", systemImage: "xmark") { browser.selection = [] }
                .buttonStyle(IconButton(symbol: 12, side: 30)).help("Clear selection (Esc)")
        }
        .buttonStyle(ChipButton(isOn: false))
        .padding(.leading, Width.edge)
        .padding(.trailing, 6)
        .frame(height: Width.header)
    }
}

/// The folders to move projects to.
struct MoveMenu: View {
    let ids: Set<UUID>
    @Environment(Library.self) private var library
    @Environment(Browser.self) private var browser

    var body: some View {
        ForEach(library.folders) { folder in Button(folder.name) { library.move(ids, to: folder.id) } }
        if !library.folders.isEmpty { Divider() }
        Button("No Folder") { library.move(ids, to: nil) }
        Button("New Folder…") { browser.naming = .newFolder(ids) }
    }
}

private struct ProjectRow: View {
    let item: MediaItem
    let click: () -> Void
    @Environment(Library.self) private var library
    @Environment(Browser.self) private var browser
    @Environment(ExportRequest.self) private var exports

    var body: some View {
        let isSelected = browser.selection.contains(item.id), isHovered = browser.hovered == item.id
        HStack(spacing: 14) {
            mark(isSelected: isSelected, isHovered: isHovered)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.ui(16)).lineLimit(1).truncationMode(.middle)
                if let excerpt = browser.excerpts[item.id], !browser.query.isEmpty {
                    Text(found(excerpt)).font(.ui(13)).foregroundStyle(Color.inkSoft).lineLimit(1)
                } else if case .failed(let reason) = item.state {
                    Text(reason).font(.ui(13)).foregroundStyle(Color.alarm).lineLimit(1)
                }
            }
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            state
            Text(day(item.addedAt)).foregroundStyle(Color.inkSoft).frame(width: Width.added, alignment: .trailing)
            HStack(spacing: 6) {
                if isHovered {
                    Button("Delete", systemImage: "trash") { browser.deleting = ids }.help("Delete")
                    Menu { menu } label: { Label("More", systemImage: "ellipsis") }.menuStyle(.button).menuIndicator(.hidden).fixedSize()
                }
            }
            .buttonStyle(IconButton(side: 35))
            .frame(width: Width.actions, height: 40, alignment: .trailing)
            // A click that just misses a button must not open the project.
            .contentShape(.rect)
            .onTapGesture {}
        }
        .font(.ui(15))
        .lineLimit(1)
        .padding(.leading, Width.edge)
        .padding(.trailing, 6)
        .frame(minHeight: 40)
        .background { if isSelected || isHovered { RoundedRectangle(cornerRadius: 4).fill(isSelected ? Color.raised : Color.raised.opacity(0.55)) } }
        .overlay(alignment: .bottom) { Rectangle().fill(Color.hairline.opacity(0.6)).frame(height: 1) }
        .contentShape(.rect)
        .onHover { browser.hovered = $0 ? item.id : browser.hovered == item.id ? nil : browser.hovered }
        .onTapGesture(perform: click)
        .draggable(ids.map(\.uuidString).joined(separator: ",")) {
            Text(ids.count == 1 ? item.title : "\(ids.count) projects").font(.ui(15)).padding(10).background(Color.page)
        }
        .contextMenu { menu }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    /// The whole selection, if this row is part of it.
    private var ids: Set<UUID> { browser.selection.contains(item.id) ? browser.selection : [item.id] }

    @ViewBuilder private func mark(isSelected: Bool, isHovered: Bool) -> some View {
        Group {
            if isSelected || isHovered || !browser.selection.isEmpty {
                Button("Select", systemImage: isSelected ? "checkmark.square.fill" : "square") { browser.toggle(item) }
                    .buttonStyle(IconButton(symbol: 16, side: 38))
            } else {
                Image(systemName: item.kind == .video ? "film" : item.kind == .recording ? "mic" : "waveform")
                    .font(.system(size: 13)).foregroundStyle(Color.inkSoft)
            }
        }
        .frame(width: 20, height: 38)
    }

    @ViewBuilder private var state: some View {
        switch item.state {
        case .done:
            Text(LanguageCatalog.name(item.detectedLanguage ?? "")).foregroundStyle(Color.inkSoft).frame(width: Width.language, alignment: .leading)
            Text(clock(item.duration)).foregroundStyle(Color.inkSoft).frame(width: Width.length, alignment: .trailing)
        case .working:
            Bar(value: item.progress).frame(width: Width.language)
            Text("\(Int(item.progress * 100))%").frame(width: Width.length, alignment: .trailing)
        case .waiting:
            Text("Waiting").foregroundStyle(Color.inkFaint).frame(width: Width.language + 14 + Width.length, alignment: .leading)
        case .failed:
            Button(item.missingLanguage == nil ? "Try again" : "Get language") {
                if let code = item.missingLanguage, LanguageCatalog.pack(for: code) != nil { browser.open(item) } else { library.redo([item]) }
            }
            .wordButton().frame(width: Width.language + 14 + Width.length, alignment: .leading)
        }
    }

    @ViewBuilder private var menu: some View {
        let ids = ids, items = library.items.filter { ids.contains($0.id) }, done = items.filter { $0.state == .done }
        if ids.count == 1 {
            Button("Open") { browser.open(item) }
            Button("Rename…") { browser.naming = .item(item.id) }
        }
        Menu("Move to") { MoveMenu(ids: ids) }
        Divider()
        Button("Export…") { exports.ids = ids }.disabled(done.isEmpty)
        Button("Copy Text") { library.copy(done, timed: false) }.disabled(done.isEmpty)
        Divider()
        Button("Transcribe Again") { library.redo(items) }
        Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting(items.map(\.url)) }
        Divider()
        Button("Delete…", role: .destructive) { browser.deleting = ids }
    }

    private func found(_ excerpt: String) -> AttributedString {
        var text = AttributedString(excerpt)
        if let range = text.range(of: browser.query, options: [.caseInsensitive, .diacriticInsensitive]) {
            text[range].backgroundColor = .marker
            text[range].foregroundColor = .marked
        }
        return text
    }
}

/// 14:05, Yesterday, 3 Dec or 3 Dec 2025
func day(_ date: Date) -> String {
    let calendar = Calendar.current, locale = Locale(identifier: "en_GB")
    if calendar.isDateInToday(date) { return date.formatted(.dateTime.hour().minute().locale(locale)) }
    if calendar.isDateInYesterday(date) { return "Yesterday" }
    let style = Date.FormatStyle(locale: locale, calendar: Calendar(identifier: .gregorian)).day().month(.abbreviated)
    return date.formatted(calendar.isDate(date, equalTo: .now, toGranularity: .year) ? style : style.year())
}

private struct PagingBar: View {
    let paging: Paging
    @Environment(Browser.self) private var browser
    @Environment(Preferences.self) private var preferences

    var body: some View {
        @Bindable var preferences = preferences
        HStack(spacing: 0) {
            Text("\(paging.range.lowerBound + 1)–\(paging.range.upperBound) of \(paging.total)").frame(width: 130, alignment: .leading)
            Spacer()
            if paging.pages > 1 {
                HStack(spacing: 2) {
                    arrow("Previous page", "chevron.left", paging.page - 1).disabled(paging.page == 0)
                    ForEach(Array(paging.numbers.enumerated()), id: \.offset) { _, number in
                        if let number {
                            Button("\(number + 1)") { browser.page = number }.buttonStyle(PageButton(isOn: number == paging.page))
                        } else {
                            Text("…").frame(width: 20)
                        }
                    }
                    arrow("Next page", "chevron.right", paging.page + 1).disabled(paging.page == paging.pages - 1)
                }
            }
            Spacer()
            Group {
                if paging.total > Paging.sizes[0] {
                    Menu {
                        Picker("Per page", selection: $preferences.pageSize) {
                            ForEach(Paging.choices(for: paging.total), id: \.self) { Text("\($0) per page").tag($0) }
                        }
                        .pickerStyle(.inline).labelsHidden()
                    } label: {
                        HStack(spacing: 5) {
                            Text("\(paging.size) per page")
                            Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
                        }
                    }
                    .menuStyle(.button).wordButton(14).menuIndicator(.hidden).fixedSize()
                }
            }
            .frame(width: 130, alignment: .trailing)
        }
        .font(.ui(14))
        .foregroundStyle(Color.inkSoft)
        .frame(height: 50)
        .onChange(of: preferences.pageSize) { browser.page = 0 }
    }

    private func arrow(_ name: String, _ symbol: String, _ page: Int) -> some View {
        Button { browser.page = page } label: { Image(systemName: symbol).font(.system(size: 11, weight: .semibold)).accessibilityLabel(name) }
            .buttonStyle(PageButton(isOn: false))
    }
}

private struct PageButton: ButtonStyle {
    let isOn: Bool
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.ui(14, bold: isOn))
            .foregroundStyle(isOn ? Color.page : Color.ink)
            .frame(minWidth: 32, minHeight: 32)
            .background(isOn ? Color.ink : isHovered && isEnabled ? Color.raised : .clear, in: .rect(cornerRadius: 3))
            .opacity(isEnabled ? 1 : 0.3)
            .contentShape(.rect)
            .onHover { isHovered = $0 }
    }
}

/// The projects on this page as flocks, each as wide as it is long. They answer to the rows below.
private struct LibrarySky: View {
    let items: [MediaItem]
    @Environment(Browser.self) private var browser
    @State private var flocks: [UUID: Flock] = [:]

    var body: some View {
        GeometryReader { area in
            let spans = spans(in: area.size.width)
            // Read out here, because a change that is only seen inside the canvas doesn't redraw it.
            let sounds = items.map { ($0.sketch ?? $0.transcript?.waveform ?? [], $0.state == .done ? 1 : $0.progress) }
            let hovered = browser.hovered, flocks = flocks
            Canvas { context, size in
                for (index, (item, span)) in zip(items, spans).enumerated() {
                    var place = context
                    place.translateBy(x: span.lowerBound, y: 0)
                    place.opacity = hovered == nil || hovered == item.id ? 1 : 0.28
                    flocks[item.id]?.draw(place, size: CGSize(width: span.upperBound - span.lowerBound, height: size.height),
                                          levels: sounds[index].0, heard: sounds[index].1, played: 1, stir: 0, time: 0)
                }
            }
            .overlay(alignment: .topLeading) {
                if let index = items.firstIndex(where: { $0.id == browser.hovered }) {
                    let middle = (spans[index].lowerBound + spans[index].upperBound) / 2
                    Text(items[index].title).font(.ui(14)).lineLimit(1).fixedSize()
                        .foregroundStyle(Color.page).padding(.horizontal, 8).frame(height: 24).background(Color.ink)
                        .frame(width: 0, alignment: middle < 160 ? .leading : middle > area.size.width - 160 ? .trailing : .center)
                        .offset(x: middle)
                }
            }
            .contentShape(.rect)
            .onContinuousHover { phase in
                if case .active(let point) = phase { browser.hovered = item(at: point.x, spans)?.id } else { browser.hovered = nil }
            }
            .gesture(SpatialTapGesture().onEnded { tap in
                if let item = item(at: tap.location.x, spans) { browser.open(item) }
            })
        }
        .onChange(of: items.map(\.id), initial: true) { _, ids in
            flocks = Dictionary(uniqueKeysWithValues: ids.map { ($0, flocks[$0] ?? Flock()) })
        }
        .accessibilityHidden(true)
    }

    private func item(at x: Double, _ spans: [ClosedRange<Double>]) -> MediaItem? {
        zip(items, spans).first { $0.1.contains(x) }?.0
    }

    /// Longer projects are wider, though not in proportion: an hour beside a minute must leave the minute visible.
    private func spans(in width: Double) -> [ClosedRange<Double>] {
        let gap = 18.0, edge = 10.0, weights = items.map { sqrt(max($0.duration, 20)) }
        let free = max(width - 2 * edge - gap * Double(max(items.count - 1, 0)), 1), unit = min(free / max(weights.reduce(0, +), 1), 34)
        var x = edge
        return weights.map { weight in
            defer { x += weight * unit + gap }
            return x...(x + weight * unit)
        }
    }
}
