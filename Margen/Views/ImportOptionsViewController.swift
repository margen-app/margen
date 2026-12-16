import Combine
import CoreData
import UIKit

// MARK: - Import options

/// The choice the reader makes before an import runs: preparing whole-book
/// audio is opt-in and off by default, with a plain statement that the text
/// will be sent to Deepgram.
final class ImportOptionsViewController: UIViewController {
    private typealias Style = MargenTheme.Companion
    var onConfirm: ((_ wantsBookAudio: Bool) -> Void)?
    /// Runs when the sheet closes without confirming, so the import
    /// coordinator can release its manual-presentation hold.
    var onCancel: (() -> Void)?
    private var didConfirm = false

    private let titleLabel: UILabel = {
        let label = UILabel()
        Style.Typography.style(label, as: .title2, weight: .bold)
        label.textColor = Style.text
        label.accessibilityTraits = .header
        return label
    }()

    private let baseLabel: UILabel = {
        let label = UILabel()
        Style.Typography.style(label, as: .subheadline)
        label.textColor = Style.muted
        label.text = "El archivo se copiará a este iPhone. El texto se queda en el dispositivo salvo lo que apruebes a continuación."
        return label
    }()

    private let audioToggle = UISwitch()
    private let audioTitleLabel: UILabel = {
        let label = UILabel()
        Style.Typography.style(label, as: .subheadline, weight: .semibold)
        label.textColor = Style.text
        label.isAccessibilityElement = false
        label.text = "Preparar audio de todo el libro"
        return label
    }()

    private let audioDetailLabel: UILabel = {
        let label = UILabel()
        Style.Typography.style(label, as: .footnote)
        label.textColor = Style.muted
        label.text = "Desactivado de forma predeterminada. Si lo activas, el texto del documento se enviará a Deepgram, "
            + "por fragmentos, para generar el audio. La importación y la lectura funcionan igual sin esta opción."
        return label
    }()

    private let importButton = UIButton(type: .system)
    private let cancelButton = UIButton(type: .system)

    init(fileName: String) {
        super.init(nibName: nil, bundle: nil)
        title = "Importar"
        titleLabel.text = fileName
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard !didConfirm else { return }
        onCancel?()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Style.canvas
        Style.styleNavigation(navigationItem)
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Cerrar", primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })

        audioToggle.isOn = false
        audioToggle.accessibilityLabel = "Preparar audio de todo el libro"
        audioToggle.onTintColor = Style.olive
        audioToggle.setContentCompressionResistancePriority(.required, for: .horizontal)
        audioToggle.setContentHuggingPriority(.required, for: .horizontal)

        importButton.configuration = Style.primary("Importar", symbol: "arrow.down.doc")
        importButton.translatesAutoresizingMaskIntoConstraints = false
        importButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        cancelButton.configuration = Style.link("Cancelar")
        cancelButton.translatesAutoresizingMaskIntoConstraints = false
        cancelButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true

        let toggleRow = UIStackView(arrangedSubviews: [audioTitleLabel, audioToggle])
        toggleRow.axis = .horizontal
        toggleRow.alignment = .center
        toggleRow.spacing = MargenTheme.Spacing.m

        let stackedAudioTitle = audioTitleLabel.widthAnchor.constraint(equalTo: toggleRow.widthAnchor)
        let layoutToggle = { (category: UIContentSizeCategory) in
            let stacked = category.isAccessibilityCategory
            toggleRow.axis = stacked ? .vertical : .horizontal
            toggleRow.alignment = stacked ? .leading : .center
            stackedAudioTitle.isActive = stacked
        }
        layoutToggle(traitCollection.preferredContentSizeCategory)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: ImportOptionsViewController, _) in
            layoutToggle(controller.traitCollection.preferredContentSizeCategory)
        }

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
        stack.alignment = .fill
        stack.spacing = MargenTheme.Spacing.m
        stack.setCustomSpacing(MargenTheme.Spacing.l, after: audioDetailLabel)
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
        ])

        importButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            let wantsAudio = self.audioToggle.isOn
            self.didConfirm = true
            self.dismiss(animated: true) {
                self.onConfirm?(wantsAudio)
            }
        }, for: .primaryActionTriggered)
        cancelButton.addAction(UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        }, for: .primaryActionTriggered)
    }
}
