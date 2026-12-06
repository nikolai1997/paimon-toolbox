import SwiftUI
import AppKit

struct MetadataArtworkView: View {
    let url: URL?
    let title: String
    var size: CGFloat = 44
    var cornerRadius: CGFloat = 10
    var lightweight = false
    var fallbackURL: URL?

    private static let bundledImages = NSCache<NSURL, NSImage>()

    var body: some View {
        ZStack {
            if lightweight {
                Color.primary.opacity(0.045)
            } else {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.thinMaterial)
            }

            if let url, url.isFileURL, let image = bundledImage(at: url) {
                artwork(Image(nsImage: image))
            } else if let url {
                AsyncImage(url: url) { phase in
                    if case .failure = phase, let fallbackURL, fallbackURL != url {
                        AsyncImage(url: fallbackURL, content: artworkPhase)
                    } else {
                        artworkPhase(phase)
                    }
                }
            } else {
                fallback
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(.quaternary)
        }
        .accessibilityLabel(title)
    }

    private func bundledImage(at url: URL) -> NSImage? {
        let key = url as NSURL
        if let image = Self.bundledImages.object(forKey: key) { return image }
        guard let image = NSImage(contentsOf: url) else { return nil }
        Self.bundledImages.setObject(image, forKey: key)
        return image
    }

    @ViewBuilder
    private func artworkPhase(_ phase: AsyncImagePhase) -> some View {
        switch phase {
        case .success(let image):
            artwork(image)
        case .empty where !lightweight:
            ProgressView().controlSize(.small)
        default:
            fallback
        }
    }

    private func artwork(_ image: Image) -> some View {
        image.resizable().scaledToFit().padding(3)
    }

    private var fallback: some View {
        Text(String(title.prefix(1)))
            .font(.system(size: max(size * 0.38, 12), weight: .semibold))
            .foregroundStyle(.secondary)
    }
}
