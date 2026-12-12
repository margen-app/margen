import CoreData
import UIKit

/// Native UIKit root of the **Repaso** tab. It picks a real document and saved
/// attempts; generation, consent, and scoring stay in `RepasoViewController`.
/// The next step sits above a chooser and a journal of saved attempts.
final class RepasoHomeViewController: UIViewController {
    private typealias Style = MargenTheme.Companion
    private let context: NSManagedObjectContext
    private let onOpenLibrary: () -> Void
    private let onOpenRepaso: (RepasoRoute) -> Void
    private let onOpenReader: (UUID, UUID?) -> Void

    private var documents: [ReadingDocument] = []
    private var sessions: [ReviewSession] = []
    private var contentFingerprint: String?

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()
    private var storeChangeObserver: NSObjectProtocol?

    init(
        context: NSManagedObjectContext,
        onOpenLibrary: @escaping () -> Void,
        onOpenRepaso: @escaping (RepasoRoute) -> Void,
        onOpenReader: @escaping (UUID, UUID?) -> Void
    ) {
        self.context = context
        self.onOpenLibrary = onOpenLibrary
        self.onOpenRepaso = onOpenRepaso
        self.onOpenReader = onOpenReader
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported.")
    }

    deinit {
        if let storeChangeObserver {
            NotificationCenter.default.removeObserver(storeChangeObserver)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Repaso"
        navigationItem.largeTitleDisplayMode = .never
        Style.styleNavigation(navigationItem)
        view.backgroundColor = Style.canvas
        view.tintColor = Style.text
        contentStack.accessibilityIdentifier = "Repaso.Contenido"
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: RepasoHomeViewController, _) in
            controller.rebuildContent()
        }

        scrollView.alwaysBounceVertical = true
        let viewportBottom: NSLayoutYAxisAnchor
        if #available(iOS 26.0, *) {
            viewportBottom = view.bottomAnchor
            scrollView.contentInsetAdjustmentBehavior = .always
        } else {
            viewportBottom = view.safeAreaLayoutGuide.bottomAnchor
            scrollView.contentInsetAdjustmentBehavior = .never
        }
        scrollView.accessibilityIdentifier = "Repaso.Desplazamiento"
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.alignment = .fill
        contentStack.spacing = 24
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        let safe = view.safeAreaLayoutGuide
        let fillWidth = contentStack.widthAnchor.constraint(
            equalTo: scrollView.frameLayoutGuide.widthAnchor,
            constant: -2 * MargenTheme.contentMargin
        )
        fillWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: safe.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: viewportBottom),
            scrollView.contentLayoutGuide.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
            contentStack.topAnchor.constraint(
                equalTo: scrollView.contentLayoutGuide.topAnchor,
                constant: MargenTheme.Spacing.xl
            ),
            contentStack.bottomAnchor.constraint(
                equalTo: scrollView.contentLayoutGuide.bottomAnchor,
                constant: -MargenTheme.Spacing.xl
            ),
            contentStack.leadingAnchor.constraint(
                greaterThanOrEqualTo: scrollView.contentLayoutGuide.leadingAnchor,
                constant: MargenTheme.contentMargin
            ),
            contentStack.trailingAnchor.constraint(
                lessThanOrEqualTo: scrollView.contentLayoutGuide.trailingAnchor,
                constant: -MargenTheme.contentMargin
            ),
            contentStack.centerXAnchor.constraint(equalTo: scrollView.contentLayoutGuide.centerXAnchor),
            contentStack.widthAnchor.constraint(lessThanOrEqualToConstant: 620),
            fillWidth,
        ])

        // Refresh when the shared view context receives changes.
        storeChangeObserver = NotificationCenter.default.addObserver(
            forName: .NSManagedObjectContextObjectsDidChange,
            object: context,
            queue: .main
        ) { [weak self] _ in
            self?.reloadData()
        }

        reloadData()
    }

    override func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        reloadData()
    }

    // MARK: - Data

    private func reloadData() {
        let documentRequest = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        documentRequest.sortDescriptors = [NSSortDescriptor(key: "importedAt", ascending: false)]
        let sessionRequest = NSFetchRequest<ReviewSession>(entityName: "ReviewSession")
        sessionRequest.sortDescriptors = [NSSortDescriptor(key: "createdAt", ascending: false)]
        documents = (try? context.fetch(documentRequest)) ?? []
        sessions = (try? context.fetch(sessionRequest)) ?? []

        let fingerprint = makeFingerprint()
        guard fingerprint != contentFingerprint else { return }
        contentFingerprint = fingerprint
        rebuildContent()
    }

    private func makeFingerprint() -> String {
        var parts: [String] = []
        for document in documents {
            parts.append([
                document.objectID.uriRepresentation().absoluteString,
                document.title,
                subtitle(document),
                document.resumableParagraphID?.uuidString ?? "-",
            ].joined(separator: "|"))
        }
        for session in sessions {
            parts.append([
                session.objectID.uriRepresentation().absoluteString,
                session.document?.objectID.uriRepresentation().absoluteString ?? "-",
                session.sectionTitle,
                sessionDetail(session),
            ].joined(separator: "|"))
        }
        return parts.joined(separator: ";")
    }

    private func rebuildContent() {
        for view in contentStack.arrangedSubviews {
            view.removeFromSuperview()
        }

        let mark = UIImageView()
        MargenTheme.TabContent.styleMark(mark)
        let brand = makeHeader("Margen")
        MargenTheme.TabContent.style(brand, as: .footnote, weight: .bold)
        brand.accessibilityTraits = .staticText
        brand.textColor = Style.text
        let identity = UIStackView(arrangedSubviews: [mark, brand])
        identity.alignment = .center
        identity.spacing = 9
        mark.widthAnchor.constraint(equalToConstant: 32).isActive = true
        mark.heightAnchor.constraint(equalToConstant: 32).isActive = true

        let heading = makeHeader("Mi repaso")
        Style.Typography.style(heading, as: .largeTitle, weight: .bold, pointSize: 42)
        heading.accessibilityIdentifier = "Repaso.Título"
        let subtitle = note("Vuelve a tus lecturas y revisa lo que recuerdas.")
        let header = UIStackView(arrangedSubviews: [identity, heading, subtitle])
        header.axis = .vertical
        header.spacing = 10
        header.setCustomSpacing(3, after: heading)
        contentStack.addArrangedSubview(header)

        if documents.isEmpty {
            contentStack.addArrangedSubview(makeEmptyLibraryView())
        } else {
            if let recent = mostRecentlyRead {
                contentStack.addArrangedSubview(makeNextStepCard(recent))
            } else {
                contentStack.addArrangedSubview(makeNoReadCard())
            }
            contentStack.addArrangedSubview(makeDocumentList())
            contentStack.addArrangedSubview(makeSavedAttempts())
        }
    }

    private var mostRecentlyRead: ReadingDocument? {
        documents
            .filter { $0.resumableParagraphID != nil }
            .max { left, right in
                (left.lastOpenedAt ?? .distantPast) < (right.lastOpenedAt ?? .distantPast)
            }
    }

    private func openRepaso(_ document: ReadingDocument, session: ReviewSession?) {
        onOpenRepaso(.repaso(
            documentID: document.id,
            currentParagraphID: document.resumableParagraphID ?? session?.lastParagraphID,
            initialSessionID: session?.id
        ))
    }

    private func subtitle(_ document: ReadingDocument) -> String {
        var parts = [document.format.displayName]
        let hasSavedPosition = document.resumableParagraphID != nil
        if hasSavedPosition {
            parts.append("Guardado")
        }
        if document.importState == .importing {
            if document.importTotal > 0 {
                parts.append("Importando \(document.importCursor) de \(document.importTotal)")
            } else {
                parts.append("Importando")
            }
        } else if document.importState == .partial {
            parts.append("Importación incompleta")
        } else if !hasSavedPosition, document.lastOpenedAt == nil {
            parts.append("Sin empezar")
        }
        return parts.joined(separator: " · ")
    }

    private func sessionDetail(_ session: ReviewSession) -> String {
        let date = session.createdAt.formatted(date: .abbreviated, time: .shortened)
        if session.isCompleted {
            return "\(date) · \(session.score) de \(session.questions.count)"
        }
        return "\(date) · Sin completar"
    }

    // MARK: - Sections

    private func makeEmptyLibraryView() -> UIView {
        let artwork = MargiView(context: .reviewPreparation)
        artwork.heightAnchor.constraint(equalToConstant: 112).isActive = true
        artwork.accessibilityIdentifier = "Repaso.Margi"
        let stack = UIStackView(arrangedSubviews: [
            artwork,
            makeHeader("Primero, una lectura"),
            note("Abre un texto y vuelve a repasar cuando hayas leído una sección."),
            prominentButton(title: "Ir a Biblioteca") { [weak self] in self?.onOpenLibrary() },
        ])
        stack.axis = .vertical
        stack.spacing = 11
        stack.accessibilityIdentifier = "Repaso.SinDocumentos"
        return stack
    }

    private func makeNextStepCard(_ document: ReadingDocument) -> UIView {
        let (card, stack) = makeCard(fill: Style.surface)
        card.accessibilityIdentifier = "Repaso.Avance"
        let prompt = note("Desde tu lectura")
        Style.Typography.style(prompt, as: .caption1, weight: .bold)
        prompt.textColor = Style.olive
        let companion = MargiView(context: .reviewPreparation)
        companion.widthAnchor.constraint(equalToConstant: 48).isActive = true
        companion.heightAnchor.constraint(equalToConstant: 48).isActive = true
        let invitation = UIStackView(arrangedSubviews: [prompt, companion])
        invitation.alignment = .center
        invitation.spacing = 8
        stack.addArrangedSubview(invitation)

        let section = savedSectionTitle(for: document)
        let heading = makeHeader(document.title)
        Style.Typography.style(heading, as: .title2, weight: .bold)
        let ruledCopy = UIStackView(arrangedSubviews: [heading, note(subtitle(document))])
        ruledCopy.axis = .vertical
        ruledCopy.spacing = 5
        if let section {
            let position = note(Style.displaySectionTitle(section))
            Style.Typography.style(position, as: .caption1)
            position.accessibilityLabel = section
            if !traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
                position.numberOfLines = 1
                position.lineBreakMode = .byTruncatingTail
            }
            ruledCopy.addArrangedSubview(position)
        }
        let cover = CompanionDocumentArtworkView()
        cover.configure(document)
        cover.widthAnchor.constraint(equalToConstant: 58).isActive = true
        cover.heightAnchor.constraint(equalToConstant: 79).isActive = true
        let entry = UIStackView(arrangedSubviews: [cover, ruledCopy])
        let stacked = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        entry.axis = stacked ? .vertical : .horizontal
        entry.alignment = stacked ? .leading : .center
        if stacked { ruledCopy.widthAnchor.constraint(equalTo: entry.widthAnchor).isActive = true }
        entry.spacing = 13
        stack.addArrangedSubview(entry)
        stack.setCustomSpacing(18, after: entry)
        stack.addArrangedSubview(prominentButton(title: "Elegir sección para repasar") { [weak self] in
            self?.openRepaso(document, session: nil)
        })
        stack.addArrangedSubview(borderedButton(title: "Continuar lectura", systemImage: "book") { [weak self] in
            self?.onOpenReader(document.id, document.resumableParagraphID)
        })
        return card
    }

    private func makeNoReadCard() -> UIView {
        let (card, stack) = makeCard(fill: Style.surface)
        card.accessibilityIdentifier = "Repaso.SinAvance"
        let copy = UIStackView(arrangedSubviews: [
            makeHeader("Aún no hay una sección leída"),
            note("Abre un texto para guardar tu avance. Luego podrás elegir qué repasar."),
        ])
        copy.axis = .vertical
        copy.spacing = 4
        let companion = MargiView(context: .resting)
        companion.widthAnchor.constraint(equalToConstant: 52).isActive = true
        companion.heightAnchor.constraint(equalToConstant: 52).isActive = true
        let open = UIStackView(arrangedSubviews: [copy, companion])
        open.alignment = .center
        open.spacing = 10
        stack.addArrangedSubview(open)
        if let first = documents.first {
            stack.addArrangedSubview(prominentButton(title: "Abrir \(first.title)") { [weak self] in
                self?.onOpenReader(first.id, nil)
            })
        }
        stack.addArrangedSubview(borderedButton(title: "Ir a Biblioteca", systemImage: "books.vertical") { [weak self] in
            self?.onOpenLibrary()
        })
        return card
    }

    private func savedSectionTitle(for document: ReadingDocument) -> String? {
        guard let id = document.resumableParagraphID else { return nil }
        let request = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
        request.predicate = NSPredicate(format: "document == %@ AND id == %@", document, id as CVarArg)
        request.fetchLimit = 1
        guard let paragraph = try? context.fetch(request).first else { return nil }
        let title = document.sections.first { $0.index == Int(paragraph.sectionIndex) }?.title ?? paragraph.sectionTitle
        guard let title, !title.isEmpty, title != document.title else { return nil }
        return title
    }

    private func note(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        Style.Typography.style(label, as: .footnote)
        label.textColor = Style.muted
        return label
    }

    private func makeDocumentList() -> UIView {
        let container = UIStackView()
        container.axis = .vertical
        container.spacing = MargenTheme.Spacing.s

        let choose = makeHeader("Elegir un texto")
        MargenTheme.TabContent.style(choose, as: .title3, weight: .bold)
        container.accessibilityIdentifier = "Repaso.Documentos"
        container.addArrangedSubview(choose)

        let list = UIStackView()
        list.axis = .vertical
        list.spacing = 8
        for document in documents {
            let row = UIStackView()
            let usesStackedActions = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
            row.axis = usesStackedActions ? .vertical : .horizontal
            row.alignment = usesStackedActions ? .fill : .center
            row.spacing = 8
            row.isLayoutMarginsRelativeArrangement = true
            row.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 8)
            list.addArrangedSubview(Style.divider())

            let main = rowButton(
                title: document.title,
                subtitle: subtitle(document),
                subtitleFont: scaledFont(.caption1),
                action: { [weak self] in
                    self?.openRepaso(document, session: nil)
                }
            )
            main.accessibilityHint = "Repasar una sección de este texto"
            row.addArrangedSubview(main)

            row.addArrangedSubview(borderedButton(
                title: "Leer",
                systemImage: "book",
                titleFont: scaledFont(.footnote)
            ) { [weak self] in
                self?.onOpenReader(document.id, document.resumableParagraphID)
            })

            list.addArrangedSubview(row)
        }
        container.addArrangedSubview(list)
        return container
    }

    private func makeSavedAttempts() -> UIView {
        let container = UIStackView()
        container.axis = .vertical
        container.spacing = MargenTheme.Spacing.s

        let heading = makeHeader("Repasos guardados")
        MargenTheme.TabContent.style(heading, as: .title3, weight: .bold)
        container.accessibilityIdentifier = "Repaso.Guardados"
        container.addArrangedSubview(heading)

        let savedSessions = sessions.filter { $0.document != nil }
        if savedSessions.isEmpty {
            container.addArrangedSubview(note("Cuando completes un repaso, podrás volver a abrirlo sin conexión."))
        } else {
            let list = UIStackView()
            list.axis = .vertical
            list.spacing = 8
            for session in savedSessions {
                guard let document = session.document else { continue }
                let detail = sessionDetail(session)
                let row = rowButton(
                    title: document.title,
                    subtitle: "\(Style.displaySectionTitle(session.sectionTitle))\n\(detail)",
                    subtitleFont: scaledFont(.caption1),
                    chevron: true,
                    action: { [weak self] in
                        self?.openRepaso(document, session: session)
                    }
                )
                row.accessibilityLabel = [document.title, session.sectionTitle, detail].joined(separator: ". ")
                row.accessibilityIdentifier = "Repaso.IntentoGuardado"
                list.addArrangedSubview(Style.divider())
                list.addArrangedSubview(row)
            }
            container.addArrangedSubview(list)
        }
        return container
    }
}

// MARK: - Shared UIKit helpers (file-private)

private func scaledFont(_ style: UIFont.TextStyle, weight: UIFont.Weight = .regular) -> UIFont {
    MargenTheme.TabContent.font(style, weight: weight)
}

private func makeHeader(_ text: String) -> UILabel {
    let label = UILabel()
    label.text = text
    label.font = scaledFont(.headline)
    label.textColor = MargenTheme.Companion.text
    label.numberOfLines = 0
    label.adjustsFontForContentSizeCategory = true
    label.accessibilityTraits = .header
    return label
}

@MainActor
private func makeCard(fill: UIColor = MargenTheme.TabContent.surface) -> (card: UIView, content: UIStackView) {
    let card = UIView()
    MargenTheme.Interface.card(card, fill: fill, radius: 15)
    card.directionalLayoutMargins = NSDirectionalEdgeInsets(
        top: MargenTheme.Spacing.l,
        leading: MargenTheme.Spacing.l,
        bottom: MargenTheme.Spacing.l,
        trailing: MargenTheme.Spacing.l
    )

    let stack = UIStackView()
    stack.axis = .vertical
    stack.alignment = .fill
    stack.spacing = MargenTheme.Spacing.m
    stack.translatesAutoresizingMaskIntoConstraints = false
    card.addSubview(stack)
    NSLayoutConstraint.activate([
        stack.topAnchor.constraint(equalTo: card.layoutMarginsGuide.topAnchor),
        stack.bottomAnchor.constraint(equalTo: card.layoutMarginsGuide.bottomAnchor),
        stack.leadingAnchor.constraint(equalTo: card.layoutMarginsGuide.leadingAnchor),
        stack.trailingAnchor.constraint(equalTo: card.layoutMarginsGuide.trailingAnchor),
    ])
    return (card, stack)
}

@MainActor
private func prominentButton(
    title: String,
    systemImage: String? = nil,
    action: @escaping () -> Void
) -> UIButton {
    let configuration = MargenTheme.Companion.primary(title, symbol: systemImage ?? "arrow.right")
    let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
    button.translatesAutoresizingMaskIntoConstraints = false
    button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    return button
}

@MainActor
private func borderedButton(
    title: String,
    systemImage: String? = nil,
    titleFont: UIFont? = nil,
    action: @escaping () -> Void
) -> UIButton {
    var configuration = MargenTheme.Companion.link(title, symbol: systemImage)
    if let titleFont {
        var attributes = AttributeContainer()
        attributes.font = titleFont
        configuration.attributedTitle = AttributedString(title, attributes: attributes)
    }
    if let systemImage {
        configuration.image = UIImage(systemName: systemImage)
        configuration.imagePlacement = .leading
        configuration.imagePadding = 6
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
            textStyle: .footnote
        )
    }
    let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
    button.translatesAutoresizingMaskIntoConstraints = false
    button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    return button
}

/// A quiet list row: main title plus optional caption subtitle and trailing
/// chevron, with the former 8 pt vertical padding and 44 pt minimum height.
private func rowButton(
    title: String,
    subtitle: String? = nil,
    subtitleFont: UIFont? = nil,
    chevron: Bool = false,
    action: @escaping () -> Void
) -> UIButton {
    var configuration = UIButton.Configuration.plain()
    configuration.contentInsets = NSDirectionalEdgeInsets(
        top: 10, leading: chevron ? 12 : 0, bottom: 10, trailing: chevron ? 12 : 0
    )
    configuration.titleAlignment = .leading
    configuration.titleLineBreakMode = .byWordWrapping
    configuration.subtitleLineBreakMode = .byWordWrapping
    configuration.titlePadding = subtitle == nil ? 0 : 3
    if let subtitle {
        var titleAttributes = AttributeContainer()
        titleAttributes.font = scaledFont(.body, weight: .semibold)
        titleAttributes.foregroundColor = MargenTheme.Companion.text
        configuration.attributedTitle = AttributedString(title, attributes: titleAttributes)
        var subtitleAttributes = AttributeContainer()
        subtitleAttributes.font = subtitleFont ?? scaledFont(.caption1)
        subtitleAttributes.foregroundColor = MargenTheme.Companion.muted
        configuration.attributedSubtitle = AttributedString(subtitle, attributes: subtitleAttributes)
    } else {
        configuration.title = title
    }
    configuration.baseForegroundColor = MargenTheme.Companion.text
    if chevron {
        configuration.image = UIImage(systemName: "chevron.right")
        configuration.imagePlacement = .trailing
        configuration.imagePadding = 8
        let indicator = MargenTheme.Companion.muted
        configuration.imageColorTransformer = UIConfigurationColorTransformer { _ in indicator }
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(
            textStyle: .caption1
        )
    }
    let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
    button.contentHorizontalAlignment = .fill
    button.translatesAutoresizingMaskIntoConstraints = false
    button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    return button
}
