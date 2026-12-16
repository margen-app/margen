import UIKit

/// The audio choice before an import starts. Preparing the full book is optional.
final class ImportOptionsViewController: UIViewController {
    private typealias Style = MargenTheme.Companion
    private let fileName: String
    private var didConfirm = false
    private var didCancel = false

    var onConfirm: ((_ wantsBookAudio: Bool) -> Void)?
    var onCancel: (() -> Void)?

    @IBOutlet private var titleLabel: UILabel! = UILabel()
    @IBOutlet private var baseLabel: UILabel! = UILabel()
    @IBOutlet private var audioTitleLabel: UILabel! = UILabel()
    @IBOutlet private var audioDetailLabel: UILabel! = UILabel()
    @IBOutlet private var audioToggle: UISwitch! = UISwitch()
    @IBOutlet private var importButton: UIButton! = UIButton(type: .system)
    @IBOutlet private var cancelButton: UIButton! = UIButton(type: .system)
    @IBOutlet private var artworkHost: UIImageView?
    @IBOutlet private var divider: UIView?
    @IBOutlet private var toggleRow: UIStackView?
    @IBOutlet private var stack: UIStackView?

    static func instantiate(fileName: String) -> ImportOptionsViewController {
        guard Bundle.main.url(forResource: "Importacion", withExtension: "storyboardc") != nil else {
            return ImportOptionsViewController(fileName: fileName)
        }
        return UIStoryboard(name: "Importacion", bundle: nil)
            .instantiateViewController(identifier: "ImportOptionsViewController") { coder in
                ImportOptionsViewController(coder: coder, fileName: fileName)
            }
    }

    private init(fileName: String) {
        self.fileName = fileName
        super.init(nibName: nil, bundle: nil)
        title = "Importar"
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

        if let stack, let toggleRow, let artworkHost {
            artworkHost.mountMargi(.importing)
            divider?.backgroundColor = Style.rule
            divider?.isAccessibilityElement = false
            configureReflow(stack: stack, toggleRow: toggleRow)
        } else {
            buildLegacyLayout()
        }
    }

    private func configureReflow(stack: UIStackView, toggleRow: UIStackView) {
        stack.setCustomSpacing(MargenTheme.Spacing.l, after: audioDetailLabel)
        let stackedTitle = audioTitleLabel.widthAnchor.constraint(equalTo: toggleRow.widthAnchor)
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

    /// Keeps the current import entry usable until the shared target registers Importacion.
    private func buildLegacyLayout() {
        baseLabel.text = "El archivo se copiará a este iPhone. El texto se queda en el dispositivo salvo lo que apruebes a continuación."
        audioTitleLabel.text = "Preparar audio de todo el libro"
        audioDetailLabel.text = "Desactivado de forma predeterminada. Si lo activas, el texto del documento se enviará a Deepgram, "
            + "por fragmentos, para generar el audio. La importación y la lectura funcionan igual sin esta opción."

        let toggleRow = UIStackView(arrangedSubviews: [audioTitleLabel, audioToggle])
        toggleRow.spacing = MargenTheme.Spacing.m
        let file = UIStackView(arrangedSubviews: [titleLabel, baseLabel])
        file.axis = .vertical
        file.spacing = 6
        let artwork = MargiView(context: .importing)
        artwork.heightAnchor.constraint(equalToConstant: 70).isActive = true
        artwork.widthAnchor.constraint(equalToConstant: 70).isActive = true
        let introduction = UIStackView(arrangedSubviews: [file, artwork])
        introduction.alignment = .center
        introduction.spacing = 12

        let stack = UIStackView(arrangedSubviews: [
            introduction, Style.divider(), toggleRow, audioDetailLabel, importButton, cancelButton,
        ])
        stack.axis = .vertical
        stack.spacing = MargenTheme.Spacing.m
        stack.translatesAutoresizingMaskIntoConstraints = false
        let scroll = UIScrollView()
        scroll.alwaysBounceVertical = true
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(stack)

        let preferredWidth = stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -40)
        preferredWidth.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            scroll.contentLayoutGuide.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            stack.centerXAnchor.constraint(equalTo: scroll.frameLayoutGuide.centerXAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: MargenTheme.Spacing.xl),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -MargenTheme.Spacing.xl),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 600),
            preferredWidth,
            importButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
            cancelButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44),
        ])
        importButton.addTarget(self, action: #selector(confirmImport), for: .primaryActionTriggered)
        cancelButton.addTarget(self, action: #selector(cancelImport), for: .primaryActionTriggered)
        configureReflow(stack: stack, toggleRow: toggleRow)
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
