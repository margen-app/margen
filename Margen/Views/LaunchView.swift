import UIKit

/// The native launch screen remains static. This view owns the app's branded
/// loading state while the store opens. An injected artwork view can host
/// Villa's animation when it becomes available.
final class LaunchOverlayView: UIView {
    private static func makeArtwork() -> UIView {
        let artwork = UIImageView(image: UIImage(named: "MargiPresentation") ?? UIImage(named: "MargiOfficial"))
        artwork.contentMode = .scaleAspectFit
        artwork.accessibilityIdentifier = "Margen.MargiArtwork"
        artwork.layer.cornerCurve = .continuous
        artwork.layer.cornerRadius = 24
        artwork.clipsToBounds = true
        artwork.accessibilityElementsHidden = true
        return artwork
    }

    private let wordmarkLabel: UILabel = {
        let label = UILabel()
        label.text = "Margen"
        MargenTheme.TabContent.style(label, as: .largeTitle, weight: .bold)
        label.textColor = MargenTheme.TabContent.text
        label.textAlignment = .center
        label.adjustsFontForContentSizeCategory = true
        return label
    }()

    override convenience init(frame: CGRect) {
        self.init(frame: frame, artwork: Self.makeArtwork())
    }

    init(frame: CGRect, artwork: UIView) {
        super.init(frame: frame)
        backgroundColor = MargenTheme.TabContent.canvas
        isUserInteractionEnabled = false

        let stack = UIStackView(arrangedSubviews: [artwork, wordmarkLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = MargenTheme.Spacing.m
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        let combined = UIAccessibilityElement(accessibilityContainer: self)
        combined.accessibilityLabel = "Margen. Abriendo Inicio."
        combined.accessibilityFrameInContainerSpace = bounds
        accessibilityElements = [combined]

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: safeAreaLayoutGuide.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: safeAreaLayoutGuide.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: safeAreaLayoutGuide.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: safeAreaLayoutGuide.trailingAnchor, constant: -20),
            artwork.widthAnchor.constraint(equalToConstant: 184).withFallbackPriority(),
            artwork.widthAnchor.constraint(lessThanOrEqualTo: safeAreaLayoutGuide.heightAnchor, multiplier: 0.48),
            artwork.heightAnchor.constraint(equalTo: artwork.widthAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func layoutSubviews() {
        super.layoutSubviews()
        accessibilityElements?.forEach { element in
            (element as? UIAccessibilityElement)?.accessibilityFrameInContainerSpace = bounds
        }
    }
}
