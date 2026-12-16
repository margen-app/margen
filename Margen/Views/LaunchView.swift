import UIKit

/// Branded loading state while the store opens. Static structure is editable
/// in LaunchOverlayView.xib; artwork and the dismiss animation stay in Swift.
final class LaunchOverlayView: UIView {
    @IBOutlet private var artworkHost: UIView!
    @IBOutlet private var wordmarkLabel: UILabel!

    private static func makeArtwork() -> UIView {
        let artwork = MargiView(context: .reading)
        artwork.accessibilityIdentifier = "Margen.MargiArtwork"
        return artwork
    }

    override convenience init(frame: CGRect) {
        self.init(frame: frame, artwork: Self.makeArtwork())
    }

    init(frame: CGRect, artwork: UIView) {
        super.init(frame: frame)
        loadInterface(artwork: artwork)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        loadInterface(artwork: Self.makeArtwork())
    }

    private func loadInterface(artwork: UIView) {
        let nib = UINib(nibName: "LaunchOverlayView", bundle: Bundle(for: LaunchOverlayView.self))
        guard let content = nib.instantiate(withOwner: self, options: nil).first as? UIView else {
            preconditionFailure("Missing LaunchOverlayView content")
        }
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: topAnchor),
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        backgroundColor = MargenTheme.Companion.canvas
        isUserInteractionEnabled = false
        wordmarkLabel.text = "Margen"
        MargenTheme.TabContent.style(wordmarkLabel, as: .largeTitle, weight: .bold)
        wordmarkLabel.textColor = MargenTheme.Companion.text
        artwork.translatesAutoresizingMaskIntoConstraints = false
        artworkHost.addSubview(artwork)
        NSLayoutConstraint.activate([
            artwork.topAnchor.constraint(equalTo: artworkHost.topAnchor),
            artwork.leadingAnchor.constraint(equalTo: artworkHost.leadingAnchor),
            artwork.trailingAnchor.constraint(equalTo: artworkHost.trailingAnchor),
            artwork.bottomAnchor.constraint(equalTo: artworkHost.bottomAnchor),
        ])
        let combined = UIAccessibilityElement(accessibilityContainer: self)
        combined.accessibilityLabel = "Margen. Abriendo Inicio."
        combined.accessibilityFrameInContainerSpace = bounds
        accessibilityElements = [combined]
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        accessibilityElements?.forEach { element in
            (element as? UIAccessibilityElement)?.accessibilityFrameInContainerSpace = bounds
        }
    }
}
