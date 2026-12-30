import SwiftUI
import MurmurCore

/// One word of a transcript, or a whole line that has no word times.
private struct Place: TextAttribute, Hashable, Comparable {
    var segment: Int
    var word = -1

    static func < (a: Place, b: Place) -> Bool { (a.segment, a.word) < (b.segment, b.word) }
}

/// Lines that belong together, for reading.
private struct Paragraph: Identifiable {
    var segments: [Segment]
    var id: Int { segments[0].id }

    static func group(_ segments: [Segment]) -> [Paragraph] {
        var paragraphs: [Paragraph] = [], length = 0
        for segment in segments {
            if let last = paragraphs.last?.segments.last {
                let isSentenceEnd = last.text.last.map { ".?!؟。？！…।".contains($0) } ?? true
                if segment.start - last.end < 1.6, length < (isSentenceEnd ? 220 : 480) {
                    paragraphs[paragraphs.count - 1].segments.append(segment)
                    length += segment.text.count
                    continue
                }
            }
            paragraphs.append(Paragraph(segments: [segment]))
            length = segment.text.count
        }
        return paragraphs
    }
}

/// The text. While it plays, the spoken word is marked and stays in view.
struct TranscriptView: View {
    let transcript: Transcript
    var search = ""
    var canEdit = false
    /// For a live recording: keeps the newest line in view.
    var followsEnd = false
    var edit: (Int, String) -> Void = { _, _ in }

    @Environment(Player.self) private var player
    @State private var paragraphs: [Paragraph] = []
    @State private var spoken: Place?
    @State private var editing: Int?
    @State private var match = 0
    /// Off once the user scrolls away by hand.
    @State private var isFollowing = true

    var body: some View {
        let isPlaying = player.isPlaying && !followsEnd
        let matches = matches
        ScrollViewReader { scroller in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    ForEach(paragraphs) { paragraph in
                        ParagraphRow(paragraph: paragraph, language: transcript.language, spoken: spoken, isPlaying: isPlaying,
                                     search: search, editing: editing, seek: { seek($0) },
                                     beginEdit: canEdit ? { editing = $0 } : nil,
                                     endEdit: { segment, text in
                                         editing = nil
                                         if let text { edit(segment, text) }
                                     })
                    }
                    Color.clear.frame(height: 40).id(Self.end)
                }
                .padding(.top, 4)
                .frame(maxWidth: 800)
                .frame(maxWidth: .infinity, alignment: player.hasPicture ? .leading : .center)
                .direction(of: transcript.language)
            }
            .scrollIndicators(.never)
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 44)
                }
            }
            .background { if !followsEnd { SpokenPlace(transcript: transcript, spoken: $spoken) } }
            .onScrollPhaseChange { _, phase in if phase == .interacting { isFollowing = false } }
            .onChange(of: isPlaying) { _, playing in if playing { isFollowing = true } }
            .onChange(of: spoken?.segment) { _, segment in
                if isPlaying, isFollowing, editing == nil { show(segment, scroller) }
            }
            .onChange(of: transcript.segments, initial: true) {
                paragraphs = Paragraph.group(transcript.segments)
                if followsEnd { withAnimation(.smooth(duration: 0.8)) { scroller.scrollTo(Self.end, anchor: .bottom) } }
            }
            .onChange(of: search) {
                match = 0
                show(self.matches.first, scroller)
            }
            .overlay(alignment: .bottom) {
                if !search.isEmpty {
                    HStack(spacing: 16) {
                        Text(matches.isEmpty ? "Not found" : "\(min(match, matches.count - 1) + 1) of \(matches.count)")
                        if matches.count > 1 {
                            Button("Previous") { step(-1, matches, scroller) }.keyboardShortcut("g", modifiers: [.command, .shift])
                            Button("Next") { step(1, matches, scroller) }.keyboardShortcut("g")
                        }
                    }
                    .font(.ui(15))
                    .wordButton()
                    .padding(.horizontal, 16).padding(.vertical, 4)
                    .background(Color.raised, in: .rect(cornerRadius: 3))
                    .padding(.bottom, 16)
                } else if isPlaying, !isFollowing {
                    Button("Back to the spoken word") { isFollowing = true; show(spoken?.segment, scroller) }
                        .buttonStyle(PrimaryButton())
                        .padding(.bottom, 16)
                }
            }
        }
    }

    private static let end = -1

    private func seek(_ place: Place) {
        guard let segment = transcript.segments.first(where: { $0.id == place.segment }) else { return }
        player.seek(to: segment.words.indices.contains(place.word) ? segment.words[place.word].start : segment.start)
        isFollowing = true
    }

    private func show(_ segment: Int?, _ scroller: ScrollViewProxy) {
        guard let segment, let paragraph = paragraphs.last(where: { $0.id <= segment }) else { return }
        withAnimation(.smooth(duration: 0.8)) { scroller.scrollTo(paragraph.id, anchor: UnitPoint(x: 0.5, y: 0.25)) }
    }

    private var matches: [Int] {
        search.isEmpty ? [] : transcript.segments.filter { $0.text.localizedStandardContains(search) }.map(\.id)
    }

    private func step(_ by: Int, _ matches: [Int], _ scroller: ScrollViewProxy) {
        match = (min(match, matches.count - 1) + by + matches.count) % matches.count
        show(matches[match], scroller)
    }
}

/// Follows the player, so that the text is only laid out again when the word changes.
private struct SpokenPlace: View {
    let transcript: Transcript
    @Binding var spoken: Place?
    @Environment(Player.self) private var player

    var body: some View {
        Color.clear.onChange(of: place, initial: true) { spoken = place }
    }

    private var place: Place? {
        guard player.time > 0, let index = transcript.segmentIndex(at: player.time) else { return nil }
        let segment = transcript.segments[index]
        return Place(segment: segment.id, word: segment.words.lastIndex { $0.start <= player.time } ?? -1)
    }
}

private struct ParagraphRow: View {
    let paragraph: Paragraph
    let language: String
    let spoken: Place?
    let isPlaying: Bool
    let search: String
    let editing: Int?
    let seek: (Place) -> Void
    let beginEdit: ((Int) -> Void)?
    let endEdit: (Int, String?) -> Void

    @Environment(Library.self) private var library
    @State private var isHovered = false
    /// The word under the pointer.
    @State private var pointed: Place?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(clock(paragraph.segments[0].start))
                .font(.ui(13))
                .foregroundStyle(Color.inkFaint)
                .frame(width: 46, alignment: .leading)
            VStack(alignment: .leading, spacing: 8) {
                if let index = paragraph.segments.firstIndex(where: { $0.id == editing }) {
                    if index > 0 { text(paragraph.segments[..<index]) }
                    LineEditor(text: paragraph.segments[index].text) { endEdit(paragraph.segments[index].id, $0) }
                    if index + 1 < paragraph.segments.count { text(paragraph.segments[(index + 1)...]) }
                } else {
                    text(paragraph.segments[...])
                }
            }
            .font(.transcript(language, 20))
            .lineSpacing(LanguageCatalog.isRightToLeft(language) ? 9 : 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 2) {
                if isHovered, editing == nil {
                    if let beginEdit {
                        Button("Correct", systemImage: "pencil") { beginEdit((pointed ?? spokenHere ?? Place(segment: paragraph.id)).segment) }
                            .help("Correct (double-click a line)")
                    }
                    Button("Copy", systemImage: "doc.on.doc") { library.copyText(paragraph.segments.map(\.text).joined(separator: " ")) }.help("Copy")
                }
            }
            .buttonStyle(IconButton(side: 32)).foregroundStyle(Color.inkSoft)
            .frame(width: 66, alignment: .trailing)
            .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 6 }
        }
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .id(paragraph.id)
    }

    private var spokenHere: Place? { spoken.flatMap { place in paragraph.segments.contains { $0.id == place.segment } ? place : nil } }

    @ViewBuilder private func text(_ segments: ArraySlice<Segment>) -> some View {
        Group {
            if search.isEmpty {
                words(segments).textRenderer(WordMarker(spoken: spoken, pointed: pointed))
            } else {
                Text(found(segments))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .overlayPreferenceValue(Text.LayoutKey.self) { layouts in
            GeometryReader { area in
                Color.clear
                    .contentShape(.rect)
                    .pointerStyle(.link)
                    .onContinuousHover { phase in
                        let place: Place? = if case .active(let point) = phase { self.place(at: point, layouts, area) } else { nil }
                        if place != pointed { pointed = place }
                    }
                    .onTapGesture(count: 2, coordinateSpace: .local) { point in
                        beginEdit?((place(at: point, layouts, area) ?? Place(segment: segments.first!.id)).segment)
                    }
                    .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                        seek(place(at: tap.location, layouts, area) ?? Place(segment: segments.first!.id))
                    })
                    .contextMenu {
                        if let beginEdit { Button("Edit First Line") { beginEdit(segments.first!.id) } }
                        Button("Copy Paragraph") { library.copyText(segments.map(\.text).joined(separator: " ")) }
                        Button("Copy with Time") {
                            library.copyText("[\(Exporter.clock(segments.first!.start))] \(segments.map(\.text).joined(separator: " "))")
                        }
                    }
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// The word under a point, or the one nearest to it on its line.
    private func place(at point: CGPoint, _ layouts: Text.LayoutKey.Value, _ area: GeometryProxy) -> Place? {
        var best: (place: Place, distance: Double)?
        for element in layouts {
            let origin = area[element.origin]
            for run in element.layout.flatMap({ $0 }) {
                guard let place = run[Place.self] else { continue }
                let rect = run.typographicBounds.rect.offsetBy(dx: origin.x, dy: origin.y)
                let x = max(rect.minX - point.x, 0, point.x - rect.maxX), y = max(rect.minY - point.y, 0, point.y - rect.maxY)
                if best.map({ x + y * 40 < $0.distance }) ?? true { best = (place, x + y * 40) }
            }
        }
        return best?.place
    }

    /// Every word knows its place, so that it can be marked and clicked.
    private func words(_ segments: ArraySlice<Segment>) -> Text {
        var result = Text(verbatim: "")
        func add(_ text: String, _ place: Place) {
            let color: Color = place == spoken ? .marked : isPlaying && spoken.map { place > $0 } ?? true ? .inkFaint : .ink
            result = result + Text(verbatim: text).foregroundStyle(color).customAttribute(place)
        }
        for segment in segments {
            if segment.id != segments.first?.id { result = result + Text(verbatim: " ") }
            if segment.words.isEmpty { add(segment.text, Place(segment: segment.id)) }
            for (index, word) in segment.words.enumerated() {
                if index > 0, word.join != true { result = result + Text(verbatim: " ") }
                add(word.text, Place(segment: segment.id, word: index))
            }
        }
        return result
    }

    private func found(_ segments: ArraySlice<Segment>) -> AttributedString {
        var text = AttributedString(segments.map(\.text).joined(separator: " "))
        var position = text.startIndex
        while let range = text[position...].range(of: search, options: [.caseInsensitive, .diacriticInsensitive]) {
            text[range].backgroundColor = .marker
            text[range].foregroundColor = .marked
            position = range.upperBound
        }
        return text
    }
}

/// Draws a stroke of yellow marker under the spoken word.
private struct WordMarker: TextRenderer {
    let spoken: Place?
    let pointed: Place?

    func draw(layout: Text.Layout, in context: inout GraphicsContext) {
        for line in layout {
            for run in line {
                guard let place = run[Place.self], place == spoken || place == pointed else { continue }
                let word = run.typographicBounds.rect
                if place == spoken {
                    context.fill(Path(word.insetBy(dx: -3, dy: word.height * 0.06)), with: .color(.marker))
                } else {
                    context.fill(Path(CGRect(x: word.minX, y: word.maxY - 2, width: word.width, height: 1.5)), with: .color(.ink))
                }
            }
        }
        for line in layout { context.draw(line) }
    }
}

private struct LineEditor: View {
    let text: String
    /// nil: leave it as it was.
    let done: (String?) -> Void
    @State private var draft = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("Text", text: $draft, axis: .vertical)
            .textFieldStyle(.plain)
            .focused($isFocused)
            .onAppear {
                draft = text
                isFocused = true
            }
            .onSubmit { done(draft) }
            .onExitCommand { done(nil) }
            .onChange(of: isFocused) { _, focused in if !focused { done(draft) } }
            .padding(.vertical, 6)
            .overlay(alignment: .bottom) { Rectangle().fill(Color.ink).frame(height: 1) }
    }
}
