import SwiftUI

/// Every screen is a page under a sky: the title and the sound above, the text below.
struct Page<Facts: View, Actions: View, Sound: View, Content: View>: View {
    let title: String
    /// Leaves room for the list of files on the left.
    var hasIndex = true
    @ViewBuilder let facts: Facts
    @ViewBuilder let actions: Actions
    @ViewBuilder let sound: Sound
    @ViewBuilder let content: Content
    @Environment(\.skyHeight) private var skyHeight

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 20) {
                    Text(title).font(.ui(34)).lineLimit(1).truncationMode(.middle).layoutPriority(-1)
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: 14) { facts }.font(.ui(15)).fixedSize()
                    Spacer(minLength: 0)
                    HStack(alignment: .firstTextBaseline, spacing: 22) { actions }.fixedSize()
                }
                .frame(height: 46)
                .padding(.top, 38)
                sound.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .padding(.horizontal, PageLayout.margin)
            .padding(.bottom, 22)
            .frame(height: skyHeight)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.leading, hasIndex ? PageLayout.margin + PageLayout.index + 30 : PageLayout.margin)
                .padding(.trailing, PageLayout.margin)
        }
        .background(alignment: .top) { SkyView().frame(height: skyHeight) }
    }
}

enum PageLayout {
    static let margin = 40.0
    static let index = 210.0

    static func skyHeight(in window: Double) -> Double { min(max(window * 0.38, 230), 320) }
}

extension EnvironmentValues {
    private struct Key: @MainActor EnvironmentKey { static let defaultValue = 300.0 }

    var skyHeight: Double {
        get { self[Key.self] }
        set { self[Key.self] = newValue }
    }
}

/// Something to say instead of a transcript.
struct Notice<Action: View>: View {
    let title: String
    let detail: String
    @ViewBuilder var action: Action

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.ui(24))
            Text(detail).font(.ui(16)).foregroundStyle(Color.inkSoft).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
            action.padding(.top, 14)
        }
        .frame(maxWidth: 460, alignment: .leading)
        .padding(.top, 8)
        .padding(.leading, 28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
