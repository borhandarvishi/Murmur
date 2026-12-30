import SwiftUI

/// Every screen is a page under a sky: the title and the sound above, the rest below.
struct Page<Crumb: View, Facts: View, Actions: View, Sound: View, Content: View>: View {
    let title: String
    /// Of the window's height.
    var skyShare = 0.38
    /// The sun moves with the playhead.
    var sunFollowsPlayer = false
    /// Small, above the title.
    @ViewBuilder let crumb: Crumb
    @ViewBuilder let facts: Facts
    @ViewBuilder let actions: Actions
    @ViewBuilder let sound: Sound
    @ViewBuilder let content: Content
    @Environment(\.windowHeight) private var windowHeight

    private var skyHeight: Double { min(max(windowHeight * skyShare, 210), 330) }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 20) {
                    Text(title).font(.ui(34)).lineLimit(1).truncationMode(.middle).layoutPriority(-1)
                        .accessibilityAddTraits(.isHeader)
                    HStack(spacing: 14) { facts }.font(.ui(15)).fixedSize()
                    Spacer(minLength: 0)
                    HStack(alignment: .firstTextBaseline, spacing: 26) { actions }.fixedSize()
                }
                .frame(height: 46)
                .padding(.top, 50)
                sound.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .overlay(alignment: .top) { HStack(spacing: 14) { crumb }.frame(height: 26).padding(.top, 28) }
            .padding(.horizontal, Self.margin)
            .padding(.bottom, 24)
            .frame(height: skyHeight)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, Self.margin)
        }
        .background(alignment: .top) { SkyView(sunFollowsPlayer: sunFollowsPlayer).frame(height: skyHeight) }
    }

    private static var margin: Double { 40 }
}

extension EnvironmentValues {
    private struct Key: @MainActor EnvironmentKey { static let defaultValue = 800.0 }

    var windowHeight: Double {
        get { self[Key.self] }
        set { self[Key.self] = newValue }
    }
}

/// Something to say instead of a list or a transcript.
struct Notice<Action: View>: View {
    let title: String
    var detail = ""
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.ui(24))
            if !detail.isEmpty {
                Text(detail).font(.ui(16)).foregroundStyle(Color.inkSoft).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            action.padding(.top, 14)
        }
        .frame(maxWidth: 420)
        .padding(.top, 36)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}
