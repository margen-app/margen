import Combine
import CoreData
import UIKit

/// The audio choice before an import starts. Preparing the full book is optional.
final class ImportOptionsViewController: UIViewController {
    private typealias Style = MargenTheme.Companion
    private let fileName: String
    private var didDecide = false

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
        guard !didDecide else { return }
        didDecide = true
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
        guard !didDecide else { return }
        didDecide = true
        let wantsAudio = audioToggle.isOn
        dismiss(animated: true) {
            self.onConfirm?(wantsAudio)
        }
    }

    @IBAction private func cancelImport() {
        dismiss(animated: true)
    }
}

// MARK: - Import progress sheet

/// Importando, Listo, Incompleto, Cancelado and Error each get their own
/// heading, symbol and primary action. Presented as a compact sheet that
/// expands when the reader needs room.
final class ImportProgressViewController: UIViewController {
    private typealias Theme = MargenTheme.TabContent
    private let importer: ImportCoordinator
    private let context: NSManagedObjectContext
    private let onOpen: (UUID) -> Void

    @IBOutlet private var stateIcon: UIImageView!
    private let artwork = MargiView(context: .importing)
    @IBOutlet private var previewCopy: UIStackView!
    @IBOutlet private var previewCard: UIStackView!
    @IBOutlet private var stateLabel: UILabel!
    @IBOutlet private var titleLabel: UILabel!
    @IBOutlet private var progressBar: UIProgressView!
    @IBOutlet private var progressLabel: UILabel!
    @IBOutlet private var spinner: UIActivityIndicatorView!
    @IBOutlet private var detailLabel: UILabel!
    @IBOutlet private var primaryButton: UIButton!
    @IBOutlet private var secondaryButton: UIButton!
    @IBOutlet private var cancelButton: UIButton!
    @IBOutlet private var contentStack: UIStackView!

    @IBOutlet private var artworkHost: UIView!
    @IBOutlet private var previewArtwork: UIImageView!
    private var primaryAction: (() -> Void)?
    private var secondaryAction: (() -> Void)?

    private let consumeFirstAnimation: ((UUID) -> Bool)?
    private var isShowingProgress = false
    private var lastAnimatedJobID: UUID?
    private var cancellables: Set<AnyCancellable> = []

    static func instantiate(
        importer: ImportCoordinator, context: NSManagedObjectContext,
        consumeFirstAnimation: ((UUID) -> Bool)? = nil,
        onOpen: @escaping (UUID) -> Void
    ) -> ImportProgressViewController {
        UIStoryboard(name: "Importacion", bundle: nil)
            .instantiateViewController(identifier: "ImportProgressViewController") { coder in
                ImportProgressViewController(
                    coder: coder, importer: importer, context: context,
                    consumeFirstAnimation: consumeFirstAnimation, onOpen: onOpen
                )
            }
    }

    private init?(
        coder: NSCoder, importer: ImportCoordinator, context: NSManagedObjectContext,
        consumeFirstAnimation: ((UUID) -> Bool)?,
        onOpen: @escaping (UUID) -> Void
    ) {
        self.importer = importer
        self.context = context
        self.onOpen = onOpen
        self.consumeFirstAnimation = consumeFirstAnimation
        super.init(coder: coder)
        title = "Importar"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Use the initializer that receives the import job.") }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isShowingProgress = true
        render()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isShowingProgress = false
        artwork.stopGesture()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        importer.endManualPresentation()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Cerrar", primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        configureLayout()

        importer.$job
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.render() }
            .store(in: &cancellables)
        let center = NotificationCenter.default
        center.publisher(for: UIApplication.didBecomeActiveNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.render() }
            .store(in: &cancellables)
        center.publisher(for: UIScene.didActivateNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                guard let self, let scene = notification.object as? UIScene,
                      self.viewIfLoaded?.window?.windowScene === scene else { return }
                self.render()
            }
            .store(in: &cancellables)
        render()
    }

    private func configureLayout() {
        view.backgroundColor = Theme.canvas
        contentStack.accessibilityIdentifier = "Importacion.Progreso.Contenido"
        previewCard.accessibilityIdentifier = "Importacion.Progreso.Tarjeta"
        stateLabel.accessibilityIdentifier = "Importacion.Progreso.Estado"
        progressBar.accessibilityIdentifier = "Importacion.Progreso.Barra"
        primaryButton.accessibilityIdentifier = "Importacion.Progreso.AccionPrincipal"
        secondaryButton.accessibilityIdentifier = "Importacion.Progreso.AccionSecundaria"
        cancelButton.accessibilityIdentifier = "Importacion.Progreso.Cancelar"
        artwork.accessibilityIdentifier = "Importación.Margi"
        previewArtwork.removeFromSuperview()
        artwork.translatesAutoresizingMaskIntoConstraints = false
        artworkHost.addSubview(artwork)
        NSLayoutConstraint.activate([
            artwork.leadingAnchor.constraint(equalTo: artworkHost.leadingAnchor),
            artwork.trailingAnchor.constraint(equalTo: artworkHost.trailingAnchor),
            artwork.topAnchor.constraint(equalTo: artworkHost.topAnchor),
            artwork.bottomAnchor.constraint(equalTo: artworkHost.bottomAnchor),
            previewCopy.widthAnchor.constraint(lessThanOrEqualTo: previewCard.layoutMarginsGuide.widthAnchor),
        ])

        let buttons: [UIButton] = [primaryButton, secondaryButton, cancelButton]
        for button in buttons {
            button.setTitle(nil, for: .normal)
            button.backgroundColor = .clear
        }
        previewCard.backgroundColor = Theme.importSurface
        previewCard.layer.cornerRadius = 20
        previewCard.layer.cornerCurve = .continuous
        previewCard.isLayoutMarginsRelativeArrangement = true
        previewCard.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 14, leading: 16, bottom: 14, trailing: 14)
        stateIcon.accessibilityElementsHidden = true
        Theme.style(stateLabel, as: .footnote, weight: .semibold)
        stateLabel.accessibilityTraits.insert(.header)
        Theme.style(titleLabel, as: .title2, weight: .bold)
        titleLabel.textColor = Theme.text
        Theme.style(progressLabel, as: .footnote)
        Theme.style(detailLabel, as: .subheadline)
        progressLabel.textColor = .secondaryLabel
        detailLabel.textColor = .secondaryLabel
        progressBar.progressTintColor = Theme.accentText
        spinner.color = Theme.accentText

        primaryButton.configuration = .borderedProminent()
        primaryButton.configuration?.baseForegroundColor = Theme.onContrastAction
        primaryButton.configuration?.baseBackgroundColor = Theme.contrastAction
        primaryButton.configuration?.cornerStyle = .capsule
        secondaryButton.configuration = .bordered()
        secondaryButton.configuration?.baseForegroundColor = Theme.accentText
        cancelButton.configuration = .bordered()
        cancelButton.configuration?.title = "Cancelar importación"
        cancelButton.configuration?.baseForegroundColor = .systemRed
        contentStack.setCustomSpacing(6, after: progressBar)

        updateLayoutForTextSize()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: ImportProgressViewController, _) in
            controller.updateLayoutForTextSize()
        }
    }

    @IBAction private func primaryTapped() { primaryAction?() }
    @IBAction private func secondaryTapped() { secondaryAction?() }

    @IBAction private func cancelTapped() {
        guard importer.job?.state == .importing else { return }
        artwork.stopGesture()
        importer.cancel()
    }

    private func updateLayoutForTextSize() {
        let large = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        previewCard.axis = large ? .vertical : .horizontal
        previewCard.alignment = large ? .leading : .center
    }

    private func render() {
        guard let job = importer.job else {
            artwork.stopGesture()
            detailLabel.text = "No hay ninguna importación en curso."
            previewCard.isHidden = true
            progressBar.isHidden = true
            spinner.isHidden = true
            spinner.stopAnimating()
            progressLabel.isHidden = true
            setButton(primaryButton, title: nil)
            setButton(secondaryButton, title: nil)
            cancelButton.isHidden = true
            return
        }

        previewCard.isHidden = false
        titleLabel.text = job.title
        updateArtwork(for: job)

        switch job.state {
        case .importing:
            applyHeader(symbol: "arrow.down.circle", text: "Importando", color: .label)
            if job.total > 0 {
                progressBar.isHidden = false
                progressBar.setProgress(Float(job.fraction), animated: !UIAccessibility.isReduceMotionEnabled)
                spinner.isHidden = true
                spinner.stopAnimating()
                progressLabel.isHidden = false
                progressLabel.text = "Procesando \(job.completed) de \(job.total)…"
            } else {
                progressBar.isHidden = true
                spinner.isHidden = false
                spinner.startAnimating()
                progressLabel.isHidden = false
                progressLabel.text = "Preparando el archivo…"
            }
            detailLabel.text = "La primera parte aparece en Biblioteca mientras continúa la importación."
            setButton(primaryButton, title: job.documentID != nil ? "Abrir ahora" : nil) { [weak self] in
                guard let self, let id = self.importer.job?.documentID else { return }
                self.dismiss(animated: true) { self.onOpen(id) }
            }
            setButton(secondaryButton, title: nil)
            cancelButton.isHidden = false

        case .ready:
            applyHeader(symbol: "checkmark.circle.fill", text: "Listo", color: .label)
            progressBar.isHidden = true
            spinner.isHidden = true
            spinner.stopAnimating()
            progressLabel.isHidden = true
            detailLabel.text = "El documento quedó guardado en Biblioteca."
            setButton(primaryButton, title: job.documentID != nil ? "Abrir documento" : nil) { [weak self] in
                guard let self, let id = self.importer.job?.documentID else { return }
                self.dismiss(animated: true) { self.onOpen(id) }
            }
            setButton(secondaryButton, title: "Cerrar") { [weak self] in
                self?.dismiss(animated: true)
            }
            cancelButton.isHidden = true

        case .partial:
            if job.wasCancelled {
                applyHeader(symbol: "exclamationmark.arrow.circlepath", text: "Cancelado", color: .label)
                detailLabel.text = "La importación se canceló donde quedó. El texto ya importado sigue disponible."
            } else {
                applyHeader(symbol: "pause.circle", text: "Importación incompleta", color: .label)
                detailLabel.text = job.errorMessage
            }
            progressBar.isHidden = true
            spinner.isHidden = true
            spinner.stopAnimating()
            progressLabel.isHidden = true
            if let id = job.documentID {
                setButton(primaryButton, title: "Continuar importación") { [weak self] in
                    guard let self else { return }
                    self.importer.resume(
                        documentID: id,
                        context: self.context,
                        title: job.title,
                        completed: job.completed,
                        total: job.total
                    )
                }
                setButton(secondaryButton, title: "Leer lo importado") { [weak self] in
                    guard let self else { return }
                    self.dismiss(animated: true) { self.onOpen(id) }
                }
            } else {
                setButton(primaryButton, title: nil)
                setButton(secondaryButton, title: nil)
            }
            cancelButton.isHidden = true

        case .failed:
            applyHeader(
                symbol: "exclamationmark.triangle.fill",
                text: "No se pudo completar la importación",
                color: .systemRed
            )
            progressBar.isHidden = true
            spinner.isHidden = true
            progressLabel.isHidden = true
            detailLabel.text = job.errorMessage ?? "Selecciona otro archivo para volver a intentar la importación."
            if let id = job.documentID {
                setButton(primaryButton, title: "Leer lo importado") { [weak self] in
                    guard let self else { return }
                    self.dismiss(animated: true) { self.onOpen(id) }
                }
            } else {
                setButton(primaryButton, title: nil)
            }
            setButton(secondaryButton, title: "Cerrar") { [weak self] in
                self?.dismiss(animated: true)
            }
            cancelButton.isHidden = true
        }
    }

    private func updateArtwork(for job: ImportCoordinator.Job) {
        let pose: MargiContext = switch job.state {
        case .importing: .importing
        case .ready: .reading
        case .failed, .partial: .reviewResult(hasMistakes: true)
        }
        artwork.setContext(pose, animated: isShowingProgress)
        guard job.state == .importing else {
            artwork.stopGesture()
            return
        }
        guard isShowingProgress, let window = viewIfLoaded?.window,
              UIApplication.shared.applicationState == .active,
              window.windowScene.map({ $0.activationState == .foregroundActive }) ?? true,
              lastAnimatedJobID != job.id else { return }
        lastAnimatedJobID = job.id
        if consumeFirstAnimation?(job.id) ?? true { artwork.play(.pageTurn) }
    }

    private func applyHeader(symbol: String, text: String, color: UIColor) {
        stateIcon.isHidden = false
        stateLabel.isHidden = false
        stateIcon.image = UIImage(systemName: symbol)
        stateIcon.tintColor = color
        stateLabel.text = text
        stateLabel.textColor = color
    }

    private func setButton(_ button: UIButton, title: String?, action: (() -> Void)? = nil) {
        if button === primaryButton {
            primaryAction = action
        } else {
            secondaryAction = action
        }
        button.isHidden = title == nil
        button.configuration?.title = title
    }
}
