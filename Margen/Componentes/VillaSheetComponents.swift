import UIKit

final class ReaderListEmptyStateView: UIView {
    @IBOutlet private var icon: UIImageView!
    @IBOutlet private var heading: UILabel!
    @IBOutlet private var message: UILabel!

    func update(title: String, detail: String, symbol: String) {
        let palette = MargenTheme.TabContent.self
        icon.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(textStyle: .title2))
        icon.tintColor = palette.accentText
        icon.accessibilityElementsHidden = true
        palette.style(heading, as: .headline, weight: .bold)
        heading.text = title
        heading.textColor = palette.text
        palette.style(message, as: .subheadline)
        message.text = detail
        message.textColor = palette.secondaryText
    }
}

extension UIButton {
    func applyVillaSheetConfiguration(_ appearance: UIButton.Configuration) {
        // Replace the Interface Builder preview with the adaptive appearance.
        setTitle(nil, for: .normal)
        backgroundColor = .clear
        configuration = appearance
    }
}

extension UIImageView {
    func installVillaSheetContent(_ content: UIView) {
        image = nil
        content.translatesAutoresizingMaskIntoConstraints = false
        addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: leadingAnchor),
            content.trailingAnchor.constraint(equalTo: trailingAnchor),
            content.topAnchor.constraint(equalTo: topAnchor),
            content.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }
}
