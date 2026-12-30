import SwiftUI
import MurmurCore

/// Asks for the language, and whether the text goes in the window or over the screen.
struct ListenSheet: View {
    @Environment(Listener.self) private var listener
    @Environment(Preferences.self) private var preferences

    var body: some View {
        @Bindable var preferences = preferences
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                choice("In the window", isOn: !preferences.floats) { WindowPicture() } pick: { preferences.floats = false }
                choice("Over the screen", isOn: preferences.floats) { FilmPicture() } pick: { preferences.floats = true }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 18)
            .background { SkyView(hasSun: false) }
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 20, verticalSpacing: 18) {
                GridRow {
                    label("Playing")
                    if listener.sources.isEmpty {
                        Text("Nothing yet").font(.ui(15)).foregroundStyle(Color.inkFaint)
                    } else {
                        SourceList(size: 18)
                    }
                }
                GridRow {
                    label("Language")
                    LanguageChips(language: $preferences.listeningLanguage)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 28)
            .padding(.top, 16)
            HStack(spacing: 12) {
                Spacer()
                Button("Cancel") { listener.isAsking = false }.buttonStyle(SoftButton()).keyboardShortcut(.cancelAction)
                LanguageGate(language: preferences.listeningLanguage, title: "Listen") {
                    listener.isAsking = false
                    listener.start(language: preferences.listeningLanguage, floating: preferences.floats)
                }
            }
            .padding(28)
        }
        .frame(width: 580)
        .background(Color.page)
        .foregroundStyle(Color.ink)
    }

    private func label(_ text: String) -> some View { Text(text).font(.ui(15)).foregroundStyle(Color.inkSoft) }

    private func choice(_ name: String, isOn: Bool, @ViewBuilder picture: () -> some View, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            VStack(spacing: 10) {
                picture()
                    .frame(width: 236, height: 142)
                    .clipShape(.rect(cornerRadius: 5))
                    .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(Color.ink, lineWidth: isOn ? 2.5 : 0) }
                    .opacity(isOn ? 1 : 0.6)
                HStack(spacing: 7) {
                    if isOn { CommaView(height: 13) }
                    Text(name).font(.ui(16, bold: isOn))
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// Large lines, the last one bright.
private struct WindowPicture: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ForEach([(120.0, 0.25), (164, 0.45), (142, 1)], id: \.0) { width, opacity in
                RoundedRectangle(cornerRadius: 2).fill(Color.ink.opacity(opacity)).frame(width: width, height: 13)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .padding(.leading, 24)
        .background(Color.page)
    }
}

/// A line of text on a dark picture.
private struct FilmPicture: View {
    var body: some View {
        LinearGradient(colors: [Color(white: 0.2), Color(white: 0.09)], startPoint: .top, endPoint: .bottom)
            .overlay { Image(systemName: "play.fill").font(.system(size: 26)).foregroundStyle(.white.opacity(0.35)).offset(y: -12) }
            .overlay(alignment: .bottom) {
                RoundedRectangle(cornerRadius: 2).fill(.white).frame(width: 130, height: 10)
                    .padding(.horizontal, 12).padding(.vertical, 8)
                    .background(.black.opacity(0.7), in: .rect(cornerRadius: 4))
                    .padding(.bottom, 14)
            }
    }
}

/// The apps that are playing.
struct SourceList: View {
    var size = 20.0
    @Environment(Listener.self) private var listener

    var body: some View {
        HStack(spacing: 14) {
            ForEach(listener.sources.prefix(3)) { source in
                HStack(spacing: 6) {
                    Image(nsImage: source.icon).resizable().frame(width: size, height: size)
                    Text(source.name).font(.ui(15)).lineLimit(1)
                }
            }
        }
    }
}
