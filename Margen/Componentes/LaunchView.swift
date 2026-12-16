import UIKit

/// Loading view in Main.storyboard, displayed while the store opens.
final class LaunchOverlayView: UIView {
    @IBOutlet private var artwork: UIImageView!
    @IBOutlet private var wordmarkLabel: UILabel!

    override func awakeFromNib() {
        super.awakeFromNib()
        backgroundColor = MargenTheme.Companion.canvas
        isUserInteractionEnabled = false
        artwork.accessibilityIdentifier = "Margen.MargiArtwork"
        artwork.accessibilityElementsHidden = true
        MargenTheme.TabContent.style(wordmarkLabel, as: .largeTitle, weight: .bold)
        wordmarkLabel.textColor = MargenTheme.Companion.text
        let combined = UIAccessibilityElement(accessibilityContainer: self)
        combined.accessibilityLabel = "Margen. Abriendo Inicio."
        accessibilityElements = [combined]
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        accessibilityElements?.forEach { element in
            (element as? UIAccessibilityElement)?.accessibilityFrameInContainerSpace = bounds
        }
    }
}
