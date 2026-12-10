import UIKit

/// A short, static-friendly transition. Reduce Motion shortens it to a brief
/// static mark in the root container instead of an animated reveal. The
/// wordmark registers once; secondary promotional copy stays out of the
/// launch.
final class LaunchOverlayView: UIView {
    private let markView: UIImageView = {
        let view = UIImageView()
        MargenTheme.TabContent.styleMark(view)
        view.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 28, weight: .semibold)
        view.layer.cornerRadius = 22
        return view
    }()

    private let wordmarkLabel: UILabel = {
        let label = UILabel()
        label.text = "Margen"
        MargenTheme.TabContent.style(label, as: .largeTitle, weight: .bold)
        label.textColor = MargenTheme.TabContent.text
        label.textAlignment = .center
        label.adjustsFontForContentSizeCategory = true
        return label
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = MargenTheme.TabContent.canvas

        let stack = UIStackView(arrangedSubviews: [markView, wordmarkLabel])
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
            markView.widthAnchor.constraint(equalToConstant: 62),
            markView.heightAnchor.constraint(equalTo: markView.widthAnchor),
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
