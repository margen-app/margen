import UIKit

/// The audio choice before an import starts. Preparing the full book is optional.
final class ImportOptionsViewController: UIViewController {
    private typealias Style = MargenTheme.Companion
    private let fileName: String
    private var didConfirm = false
    private var didCancel = false

    var onConfirm: ((_ wantsBookAudio: Bool) -> Void)?
    var onCancel: (() -> Void)?

    @IBOutlet private var titleLabel: UILabel!
    @IBOutlet private var baseLabel: UILabel!
    @IBOutlet private var audioTitleLabel: UILabel!
    @IBOutlet private var audioDetailLabel: UILabel!
    @IBOutlet private var audioToggle: UISwitch!
    @IBOutlet private var importButton: UIButton!
    @IBOutlet private var cancelButton: UIButton!
    @IBOutlet private var artworkHost: UIImageView!
    @IBOutlet private var divider: UIView!
    @IBOutlet private var toggleRow: UIStackView!
    @IBOutlet private var stack: UIStackView!

    static func instantiate(fileName: String) -> ImportOptionsViewController {
        UIStoryboard(name: "Importacion", bundle: nil)
            .instantiateViewController(identifier: "ImportOptionsViewController") { coder in
                ImportOptionsViewController(coder: coder, fileName: fileName)
            }
    }

    private init?(coder: NSCoder, fileName: String) {
        self.fileName = fileName
        super.init(coder: coder)
        title = "Importar"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use the initializer that receives the selected file.") }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard !didConfirm, !didCancel else { return }
        didCancel = true
        onCancel?()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Style.canvas
        Style.styleNavigation(navigationItem)
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Cerrar", primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })

        Style.Typography.style(titleLabel, as: .title2, weight: .bold)
        titleLabel.text = fileName
        titleLabel.accessibilityIdentifier = "Importacion.Opciones.Archivo"
        titleLabel.textColor = Style.text
        titleLabel.accessibilityTraits = .header
        Style.Typography.style(baseLabel, as: .subheadline)
        baseLabel.textColor = Style.muted
        Style.Typography.style(audioTitleLabel, as: .subheadline, weight: .semibold)
        audioTitleLabel.textColor = Style.text
        audioTitleLabel.isAccessibilityElement = false
        Style.Typography.style(audioDetailLabel, as: .footnote)
        audioDetailLabel.textColor = Style.muted

        audioToggle.isOn = false
        audioToggle.accessibilityIdentifier = "Importacion.Opciones.Audio"
        audioToggle.accessibilityLabel = "Preparar audio de todo el libro"
        audioToggle.onTintColor = Style.olive
        audioToggle.setContentCompressionResistancePriority(.required, for: .horizontal)
        audioToggle.setContentHuggingPriority(.required, for: .horizontal)

        importButton.setTitle(nil, for: .normal)
        importButton.backgroundColor = .clear
        importButton.configuration = Style.primary("Importar", symbol: "arrow.down.doc")
        importButton.accessibilityIdentifier = "Importacion.Opciones.Confirmar"
        cancelButton.setTitle(nil, for: .normal)
        cancelButton.backgroundColor = .clear
        cancelButton.configuration = Style.link("Cancelar")
        cancelButton.accessibilityIdentifier = "Importacion.Opciones.Cancelar"

        artworkHost.mountMargi(.importing)
        divider.backgroundColor = Style.rule
        divider.isAccessibilityElement = false
        configureReflow(stack: stack, toggleRow: toggleRow)
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        // UIStackView lays out the alignment rect, which can be smaller than the native switch frame.
        let alignment = CGRect(origin: .zero, size: audioToggle.intrinsicContentSize)
        let frame = audioToggle.frame(forAlignmentRect: alignment)
        let horizontal = max(0, alignment.minX - frame.minX, frame.maxX - alignment.maxX)
        let vertical = max(0, alignment.minY - frame.minY, frame.maxY - alignment.maxY)
        let scale = max(traitCollection.displayScale, 1)
        let horizontalInset = (ceil(horizontal * scale) + 1) / scale
        let verticalInset = (ceil(vertical * scale) + 1) / scale
        let margins = UIEdgeInsets(top: verticalInset, left: horizontalInset, bottom: verticalInset, right: horizontalInset)
        if toggleRow.layoutMargins != margins { toggleRow.layoutMargins = margins }
    }

    private func configureReflow(stack: UIStackView, toggleRow: UIStackView) {
        stack.setCustomSpacing(MargenTheme.Spacing.l, after: audioDetailLabel)
        toggleRow.insetsLayoutMarginsFromSafeArea = false
        toggleRow.isLayoutMarginsRelativeArrangement = true
        let stackedTitle = audioTitleLabel.widthAnchor.constraint(equalTo: toggleRow.layoutMarginsGuide.widthAnchor)
        let update = { (category: UIContentSizeCategory) in
            let stacked = category.isAccessibilityCategory
            toggleRow.axis = stacked ? .vertical : .horizontal
            toggleRow.alignment = stacked ? .leading : .center
            stackedTitle.isActive = stacked
        }
        update(traitCollection.preferredContentSizeCategory)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: ImportOptionsViewController, _) in
            update(controller.traitCollection.preferredContentSizeCategory)
        }
    }

    @IBAction private func confirmImport() {
        guard !didConfirm, !didCancel else { return }
        didConfirm = true
        let wantsAudio = audioToggle.isOn
        dismiss(animated: true) {
            self.onConfirm?(wantsAudio)
        }
    }

    @IBAction private func cancelImport() {
        dismiss(animated: true)
    }
}
