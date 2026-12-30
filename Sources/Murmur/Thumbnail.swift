import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

/// A picture of the file from Finder's own cache, or a symbol for sound.
struct Thumbnail: View {
    let url: URL
    var width: CGFloat = 52
    @Environment(\.displayScale) private var scale
    @State private var image: NSImage?

    private var isSound: Bool { UTType(filenameExtension: url.pathExtension)?.conforms(to: .audio) ?? (url.pathExtension == "opus") }

    var body: some View {
        ZStack {
            Color.raised
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: isSound ? "waveform" : "film")
                    .font(.system(size: width * 0.28, weight: .medium))
                    .foregroundStyle(Color.inkFaint)
            }
        }
        .frame(width: width, height: width * 0.68)
        .clipShape(.rect(cornerRadius: 7))
        .accessibilityHidden(true)
        .task(id: url) {
            guard !isSound else { return }
            let request = QLThumbnailGenerator.Request(
                fileAt: url, size: CGSize(width: width, height: width * 0.68), scale: scale, representationTypes: .thumbnail)
            image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
        }
    }
}
