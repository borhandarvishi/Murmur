import SwiftUI
import MurmurCore

/// The text. While it plays, the line being spoken stands out and stays in view.
struct TranscriptView: View {
    let transcript: Transcript
    var search = ""
    var canEdit = false
    /// For a live recording: keeps the newest line in view.
    var followsEnd = false
    var edit: (Int, String) -> Void = { _, _ in }

    @Environment(Player.self) private var player
    @State private var editing: Int?
    @State private var match = 0
    /// Off once the user scrolls away by hand.
    @State private var isFollowing = true

    var body: some View {
        let current = followsEnd ? nil : transcript.segmentIndex(at: player.time)
        let matches = matches
        let isPlaying = player.isPlaying && !followsEnd
        ScrollViewReader { scroller in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(transcript.segments) { segment in
                        SegmentRow(segment: segment, language: transcript.language,
                                   isCurrent: segment.id == current && (isPlaying || player.time > 0),
                                   isDimmed: isPlaying && segment.id != current && search.isEmpty,
                                   time: segment.id == current && isPlaying ? player.time : nil,
                                   search: search, isEditing: editing == segment.id,
                                   seek: { player.seek(to: segment.start) },
                                   beginEdit: canEdit ? { editing = segment.id } : nil,
                                   endEdit: { text in
                                       editing = nil
                                       if let text { edit(segment.id, text) }
                                   })
                        .id(segment.id)
                    }
                }
                .direction(of: transcript.language)
                .padding(.horizontal, 12)
                .padding(.bottom, 40)
                .frame(maxWidth: 780)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.never)
            .mask {
                VStack(spacing: 0) {
                    Color.black
                    LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 36)
                }
            }
            .onScrollPhaseChange { _, phase in if phase == .interacting { isFollowing = false } }
            .onChange(of: isPlaying) { _, playing in if playing { isFollowing = true } }
            .onChange(of: current) { _, current in
                if isPlaying, isFollowing, editing == nil { show(current, scroller) }
            }
            .onChange(of: transcript.segments.count) { _, count in
                if followsEnd { withAnimation(.smooth) { scroller.scrollTo(count - 1, anchor: .bottom) } }
            }
            .onChange(of: search) {
                match = 0
                if let first = self.matches.first { scroller.scrollTo(first, anchor: .center) }
            }
            .overlay(alignment: .bottom) {
                if !search.isEmpty {
                    HStack(spacing: 4) {
                        Text(matches.isEmpty ? "Not found" : "\(min(match, matches.count - 1) + 1) of \(matches.count)")
                            .font(.time(12)).padding(.horizontal, 8)
                        if matches.count > 1 {
                            Button("Previous", systemImage: "chevron.up") { step(-1, matches, scroller) }
                            Button("Next", systemImage: "chevron.down") { step(1, matches, scroller) }
                        }
                    }
                    .buttonStyle(IconButton(size: 26))
                    .padding(5)
                    .background(Color.raised, in: .capsule)
                    .padding(.bottom, 10)
                } else if isPlaying, !isFollowing {
                    Button { isFollowing = true; show(current, scroller) } label: { Label("Back to playback", systemImage: "arrow.up.and.down.text.horizontal") }
                        .buttonStyle(SoftButton())
                        .padding(.bottom, 10)
                }
            }
        }
    }

    private func show(_ segment: Int?, _ scroller: ScrollViewProxy) {
        guard let segment else { return }
        withAnimation(.smooth(duration: 0.45)) { scroller.scrollTo(segment, anchor: UnitPoint(x: 0.5, y: 0.4)) }
    }

    private var matches: [Int] {
        search.isEmpty ? [] : transcript.segments.filter { $0.text.localizedStandardContains(search) }.map(\.id)
    }

    private func step(_ by: Int, _ matches: [Int], _ scroller: ScrollViewProxy) {
        match = (min(match, matches.count - 1) + by + matches.count) % matches.count
        withAnimation(.smooth) { scroller.scrollTo(matches[match], anchor: .center) }
    }
}

private struct SegmentRow: View {
    let segment: Segment
    let language: String
    let isCurrent: Bool
    let isDimmed: Bool
    /// Where playback is, while this line is being spoken.
    let time: Double?
    let search: String
    let isEditing: Bool
    let seek: () -> Void
    let beginEdit: (() -> Void)?
    let endEdit: (String?) -> Void

    @Environment(Library.self) private var library
    @State private var draft = ""
    @State private var isHovered = false
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 18) {
            Text(clock(segment.start))
                .font(.time(12))
                .foregroundStyle(isCurrent ? Color.accent : Color.inkFaint)
                .frame(width: 48, alignment: .trailing)
            Group {
                if isEditing {
                    TextField("Text", text: $draft, axis: .vertical)
                        .textFieldStyle(.plain)
                        .focused($isFocused)
                        .onAppear {
                            draft = segment.text
                            isFocused = true
                        }
                        .onSubmit { endEdit(draft) }
                        .onExitCommand { endEdit(nil) }
                        .onChange(of: isFocused) { _, focused in if !focused { endEdit(draft) } }
                } else {
                    Text(styled)
                }
            }
            .font(.transcript(language, 18))
            .lineSpacing(6)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(isEditing ? Color.accent.opacity(0.12) : isHovered ? Color.raised.opacity(0.6) : .clear, in: .rect(cornerRadius: 12))
        .overlay(alignment: .topTrailing) {
            if isHovered, !isEditing {
                HStack(spacing: 0) {
                    if let beginEdit { Button("Edit", systemImage: "pencil", action: beginEdit).help("Edit") }
                    Button("Copy", systemImage: "doc.on.doc") { library.copyText(segment.text) }.help("Copy")
                }
                .buttonStyle(IconButton(size: 28))
                .background(Color.raised, in: .capsule)
                .padding(5)
            }
        }
        .opacity(isDimmed && !isHovered ? 0.4 : 1)
        .animation(.smooth(duration: 0.3), value: isDimmed)
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .onTapGesture(count: 2) { beginEdit?() }
        .simultaneousGesture(TapGesture().onEnded { if !isEditing { seek() } })
        .contextMenu {
            if let beginEdit { Button("Edit", action: beginEdit) }
            Button("Copy") { library.copyText(segment.text) }
            Button("Copy with Time") { library.copyText("[\(Exporter.clock(segment.start))] \(segment.text)") }
        }
    }

    /// The text with the word being spoken and the search matches marked.
    private var styled: AttributedString {
        var text = AttributedString(segment.text)
        if let time, let index = segment.words.lastIndex(where: { $0.start <= time }) {
            var position = text.startIndex
            for (number, word) in segment.words.enumerated() {
                guard let range = text[position...].range(of: word.text) else { break }
                if number == index {
                    text[range].foregroundColor = .accent
                    break
                }
                position = range.upperBound
            }
        }
        if !search.isEmpty {
            var position = text.startIndex
            while let range = text[position...].range(of: search, options: [.caseInsensitive, .diacriticInsensitive]) {
                text[range].backgroundColor = .accent.opacity(0.35)
                position = range.upperBound
            }
        }
        return text
    }
}
