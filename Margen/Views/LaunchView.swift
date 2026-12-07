import UIKit

/// A short, static-friendly transition. Reduce Motion shortens it to a brief
/// static mark in the root container instead of an animated reveal. The
/// wordmark registers once; secondary promotional copy stays out of the
/// launch.
final class LaunchOverlayView: UIView {
    private let markView: UIImageView = {
        let configuration = UIImage.SymbolConfiguration(paletteColors: [.label])
        let view = UIImageView(image: UIImage(systemName: "book.closed", withConfiguration: configuration))
        view.tintColor = MargenTheme.accent
        view.contentMode = .scaleAspectFit
        view.preferredSymbolConfiguration = UIImage.SymbolConfiguration(
            pointSize: UIFontMetrics(forTextStyle: .largeTitle).scaledValue(for: 40),
            weight: .light
        )
        view.accessibilityElementsHidden = true
        return view
    }()

    private let wordmarkLabel: UILabel = {
        let label = UILabel()
        label.text = "Margen"
        label.font = MargenTheme.serif(.largeTitle, weight: .semibold)
        label.textColor = .label
        label.adjustsFontForContentSizeCategory = true
        return label
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemBackground

        let stack = UIStackView(arrangedSubviews: [markView, wordmarkLabel])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = MargenTheme.Spacing.m
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        let combined = UIAccessibilityElement(accessibilityContainer: self)
        combined.accessibilityLabel = "Margen. Abriendo Inicio."
        combined.accessibilityFrameInContainerSpace = bounds

        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor),
            markView.heightAnchor.constraint(equalToConstant: 48),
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
