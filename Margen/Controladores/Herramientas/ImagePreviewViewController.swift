import UIKit

final class ImagePreviewViewController: UIViewController, UIScrollViewDelegate {
    private let image: UIImage
    @IBOutlet private var scrollView: UIScrollView!
    @IBOutlet private var imageView: UIImageView!

    private init?(coder: NSCoder, image: UIImage) {
        self.image = image
        super.init(coder: coder)
    }

    static func fromStoryboard(image: UIImage) -> ImagePreviewViewController {
        UIStoryboard(name: "Herramientas", bundle: nil)
            .instantiateViewController(identifier: "ImagePreviewViewController") { coder in
                ImagePreviewViewController(coder: coder, image: image)
            }
    }

    // Dependencies must be supplied by the typed creator above.
    required init?(coder: NSCoder) { return nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        scrollView.delegate = self
        view.tintColor = .white
        imageView.image = image

        imageView.isAccessibilityElement = true
        imageView.accessibilityLabel = "Imagen del documento"
        imageView.accessibilityCustomActions = [UIAccessibilityCustomAction(name: "Cerrar") { [weak self] _ in
            self?.dismissPreview()
            return true
        }]
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    @IBAction private func dismissPreview() {
        dismiss(animated: true)
    }
}
