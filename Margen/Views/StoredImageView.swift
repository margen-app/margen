import SwiftUI
import UIKit

/// In-memory cache for exported document images so flipping between pages or
/// scrolling past a figure does not re-decode the file.
final class StoredImageCache: @unchecked Sendable {
    static let shared = StoredImageCache()
    private let cache = NSCache<NSString, UIImage>()

    func image(forKey key: String) -> UIImage? {
        cache.object(forKey: key as NSString)
    }

    func store(_ image: UIImage?, forKey key: String) {
        guard let image else { return }
        cache.setObject(image, forKey: key as NSString)
    }
}

/// Shows one image paragraph: a figure exported from an EPUB at import time.
/// The file loads off the main actor, scales to fit the column, and opens a
/// full-screen preview on tap so figures stay readable in papers.
struct StoredImageView: View {
    let relativePath: String

    @State private var image: UIImage?
    @State private var showsPreview = false

    private var isVector: Bool {
        relativePath.hasSuffix(".svg")
    }

    var body: some View {
        Group {
            if isVector {
                Label("Figura vectorial del documento", systemImage: "vector.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity)
                    .clipShape(RoundedRectangle(cornerRadius: MargenTheme.cardRadius, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: MargenTheme.cardRadius, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                    }
                    .onTapGesture { showsPreview = true }
                    .fullScreenCover(isPresented: $showsPreview) {
                        ImagePreview(image: image)
                    }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .padding(.vertical, 4)
        .accessibilityLabel("Imagen del documento")
        .task(id: relativePath) {
            await load()
        }
    }

    private func load() async {
        if let cached = StoredImageCache.shared.image(forKey: relativePath) {
            image = cached
            return
        }
        guard let url = DocumentStorage.imageURL(relativePath: relativePath) else {
            image = nil
            return
        }
        let path = url.path
        let decoded = await Task.detached(priority: .userInitiated) {
            UIImage(contentsOfFile: path)
        }.value
        StoredImageCache.shared.store(decoded, forKey: relativePath)
        image = decoded
    }
}

/// Full-screen figure preview: tap to dismiss, pinch and zoom by dragging
/// with the standard scroll view interaction.
private struct ImagePreview: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZoomableImageView(image: image)
            .background(.black)
            .ignoresSafeArea()
            .onTapGesture { dismiss() }
            .accessibilityAction { dismiss() }
    }
}

private struct ZoomableImageView: UIViewRepresentable {
    let image: UIImage

    func makeUIView(context: Context) -> UIScrollView {
        let scrollView = UIScrollView()
        scrollView.minimumZoomScale = 1
        scrollView.maximumZoomScale = 5
        scrollView.delegate = context.coordinator
        scrollView.showsVerticalScrollIndicator = false
        scrollView.showsHorizontalScrollIndicator = false

        let imageView = UIImageView(image: image)
        imageView.contentMode = .scaleAspectFit
        imageView.frame = scrollView.bounds
        imageView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        scrollView.addSubview(imageView)
        context.coordinator.imageView = imageView
        return scrollView
    }

    func updateUIView(_ scrollView: UIScrollView, context: Context) {
        context.coordinator.imageView?.image = image
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    final class Coordinator: NSObject, UIScrollViewDelegate {
        var imageView: UIImageView?

        func viewForZooming(in scrollView: UIScrollView) -> UIView? {
            imageView
        }
    }
}
