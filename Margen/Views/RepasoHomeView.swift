import CoreData
import SwiftUI
import UIKit

/// Native UIKit root of the **Repaso** tab. It picks a real document and saved
/// attempts; generation, consent, and scoring stay in `RepasoViewController`.
/// The next step sits in one prominent card above the quieter chooser and
/// history. This replaces the former SwiftUI `RepasoHomeView` with the same
/// data sources, refresh behavior, and routing callbacks.
final class RepasoHomeViewController: UIViewController {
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
        view.backgroundColor = .systemBackground
        view.tintColor = UIColor(MargenTheme.accent)

        scrollView.alwaysBounceVertical = true
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.alignment = .fill
        contentStack.spacing = MargenTheme.Spacing.xl
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        // The former layout centered a 620 pt column with a 16 pt margin.
        let fillWidth = contentStack.widthAnchor.constraint(
            equalTo: scrollView.frameLayoutGuide.widthAnchor,
            constant: -2 * MargenTheme.contentMargin
        )
        fillWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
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

        // The SwiftUI FetchRequest refreshed live; Core Data change
        // notifications play the same role here.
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
            .filter { $0.lastOpenedAt != nil || $0.resumableParagraphID != nil }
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
        if document.resumableParagraphID != nil {
            parts.append("Guardado")
        }
        if document.importState == .importing {
            parts.append("Importando \(document.importCursor) de \(document.importTotal)")
        } else if document.importState == .partial {
            parts.append("Importación incompleta")
        } else if document.lastOpenedAt == nil {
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
        let icon = UIImageView(image: UIImage(systemName: "text.book.closed"))
        icon.tintColor = .secondaryLabel
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(pointSize: 42)
        icon.contentMode = .center

        let titleLabel = UILabel()
        titleLabel.text = "Primero, una lectura"
        titleLabel.font = scaledFont(.title3, weight: .semibold)
        titleLabel.textAlignment = .center
        titleLabel.numberOfLines = 0

        let descriptionLabel = UILabel()
        descriptionLabel.text = "El repaso usa la sección de un texto que ya leíste. Importa un archivo en Biblioteca para empezar."
        descriptionLabel.font = scaledFont(.footnote)
        descriptionLabel.textColor = .secondaryLabel
        descriptionLabel.textAlignment = .center
        descriptionLabel.numberOfLines = 0

        let stack = UIStackView(arrangedSubviews: [icon, titleLabel, descriptionLabel, prominentButton(title: "Ir a Biblioteca") { [weak self] in
            self?.onOpenLibrary()
        }])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = MargenTheme.Spacing.m
        stack.isLayoutMarginsRelativeArrangement = true
        stack.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: MargenTheme.Spacing.xxl,
            leading: MargenTheme.contentMargin,
            bottom: MargenTheme.Spacing.xxl,
            trailing: MargenTheme.contentMargin
        )
        return stack
    }

    /// The next step, visually apart from the history below.
    private func makeNextStepCard(_ document: ReadingDocument) -> UIView {
        let (card, stack) = makeCard()

        stack.addArrangedSubview(iconLabel(
            "checkmark.circle",
            "Siguiente repaso",
            font: scaledFont(.footnote, weight: .semibold),
            color: .secondaryLabel
        ))

        let titleLabel = UILabel()
        titleLabel.text = document.title
        titleLabel.font = scaledFont(.title3, weight: .semibold, design: .serif)
        titleLabel.numberOfLines = 0
        stack.addArrangedSubview(titleLabel)

        let subtitleLabel = UILabel()
        subtitleLabel.text = subtitle(document)
        subtitleLabel.font = scaledFont(.subheadline)
        subtitleLabel.textColor = .secondaryLabel
        subtitleLabel.numberOfLines = 0
        stack.addArrangedSubview(subtitleLabel)

        let buttons = UIStackView(arrangedSubviews: [
            prominentButton(title: "Repasar una sección", systemImage: "checkmark.circle") { [weak self] in
                self?.openRepaso(document, session: nil)
            },
            borderedButton(title: "Continuar lectura", systemImage: "book") { [weak self] in
                self?.onOpenReader(document.id, document.resumableParagraphID)
            },
        ])
        buttons.axis = .vertical
        buttons.spacing = MargenTheme.Spacing.s
        stack.addArrangedSubview(buttons)

        return card
    }

    private func makeNoReadCard() -> UIView {
        let (card, stack) = makeCard()

        stack.addArrangedSubview(iconLabel(
            "text.book.closed",
            "Aún no hay una sección leída",
            font: scaledFont(.headline),
            color: .label
        ))

        let detailLabel = UILabel()
        detailLabel.text = "Abre un texto y lee un tramo. Después podrás repasar solo esa parte."
        detailLabel.font = scaledFont(.footnote)
        detailLabel.textColor = .secondaryLabel
        detailLabel.numberOfLines = 0
        stack.addArrangedSubview(detailLabel)

        let buttons = UIStackView()
        buttons.axis = .vertical
        buttons.spacing = MargenTheme.Spacing.s
        if let first = documents.first {
            buttons.addArrangedSubview(prominentButton(title: "Abrir \(first.title)") { [weak self] in
                self?.onOpenReader(first.id, nil)
            })
        }
        buttons.addArrangedSubview(borderedButton(title: "Ir a Biblioteca", systemImage: "books.vertical") { [weak self] in
            self?.onOpenLibrary()
        })
        stack.addArrangedSubview(buttons)

        return card
    }

    private func makeDocumentList() -> UIView {
        let container = UIStackView()
        container.axis = .vertical
        container.spacing = MargenTheme.Spacing.s

        container.addArrangedSubview(makeHeader("Elegir un texto"))

        let list = UIStackView()
        list.axis = .vertical
        list.spacing = 0
        for document in documents {
            let row = UIStackView()
            row.axis = .horizontal
            row.alignment = .center
            row.spacing = MargenTheme.Spacing.m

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
            if document.objectID != documents.last?.objectID {
                list.addArrangedSubview(makeDivider())
            }
        }
        container.addArrangedSubview(list)
        return container
    }

    private func makeSavedAttempts() -> UIView {
        let container = UIStackView()
        container.axis = .vertical
        container.spacing = MargenTheme.Spacing.s

        container.addArrangedSubview(makeHeader("Repasos guardados"))

        let savedSessions = sessions.filter { $0.document != nil }
        if savedSessions.isEmpty {
            let emptyLabel = UILabel()
            emptyLabel.text = "Todavía no hay repasos guardados. Completa uno y podrás abrirlo sin conexión."
            emptyLabel.font = scaledFont(.footnote)
            emptyLabel.textColor = .secondaryLabel
            emptyLabel.numberOfLines = 0
            container.addArrangedSubview(emptyLabel)
        } else {
            let list = UIStackView()
            list.axis = .vertical
            list.spacing = 0
            for session in savedSessions {
                guard let document = session.document else { continue }
                let row = rowButton(
                    title: document.title,
                    subtitle: "\(session.sectionTitle)\n\(sessionDetail(session))",
                    subtitleFont: scaledFont(.caption1),
                    chevron: true,
                    action: { [weak self] in
                        self?.openRepaso(document, session: session)
                    }
                )
                list.addArrangedSubview(row)
                if session.objectID != savedSessions.last?.objectID {
                    list.addArrangedSubview(makeDivider())
                }
            }
            container.addArrangedSubview(list)
        }
        return container
    }
}

// MARK: - Shared UIKit helpers (file-private)

private func scaledFont(
    _ textStyle: UIFont.TextStyle,
    weight: UIFont.Weight = .regular,
    design: UIFontDescriptor.SystemDesign? = nil
) -> UIFont {
    let base = UIFont.preferredFont(forTextStyle: textStyle)
    var descriptor = base.fontDescriptor
    if let design, let designed = descriptor.withDesign(design) {
        descriptor = designed
    }
    if weight != .regular {
        descriptor = descriptor.addingAttributes([
            .traits: [UIFontDescriptor.TraitKey.weight: weight]
        ])
    }
    return UIFont(descriptor: descriptor, size: base.pointSize)
}

private func makeHeader(_ text: String) -> UILabel {
    let label = UILabel()
    label.text = text
    label.font = scaledFont(.headline)
    label.numberOfLines = 0
    label.accessibilityTraits = .header
    return label
}

private func makeDivider() -> UIView {
    let divider = UIView()
    divider.translatesAutoresizingMaskIntoConstraints = false
    divider.backgroundColor = .separator
    divider.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
    return divider
}

private func iconLabel(
    _ systemName: String,
    _ text: String,
    font: UIFont,
    color: UIColor
) -> UIView {
    let icon = UIImageView(image: UIImage(systemName: systemName))
    icon.tintColor = color
    icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(
        pointSize: font.pointSize,
        weight: .semibold
    )
    icon.contentMode = .center

    let label = UILabel()
    label.text = text
    label.font = font
    label.textColor = color
    label.numberOfLines = 0

    let stack = UIStackView(arrangedSubviews: [icon, label])
    stack.axis = .horizontal
    stack.alignment = .center
    stack.spacing = 6
    return stack
}

private func makeCard() -> (card: UIView, content: UIStackView) {
    let card = UIView()
    card.backgroundColor = .quaternarySystemFill
    card.layer.cornerRadius = MargenTheme.cardRadius
    card.layer.cornerCurve = .continuous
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

private func prominentButton(
    title: String,
    systemImage: String? = nil,
    action: @escaping () -> Void
) -> UIButton {
    var configuration = UIButton.Configuration.borderedProminent()
    configuration.title = title
    configuration.titleLineBreakMode = .byWordWrapping
    configuration.titleAlignment = .leading
    configuration.contentInsets = NSDirectionalEdgeInsets(
        top: 10, leading: 16, bottom: 10, trailing: 16
    )
    if let systemImage {
        configuration.image = UIImage(systemName: systemImage)
        configuration.imagePlacement = .leading
        configuration.imagePadding = 6
    }
    let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
    button.translatesAutoresizingMaskIntoConstraints = false
    button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    return button
}

private func borderedButton(
    title: String,
    systemImage: String? = nil,
    titleFont: UIFont? = nil,
    action: @escaping () -> Void
) -> UIButton {
    var configuration = UIButton.Configuration.bordered()
    configuration.title = title
    configuration.titleLineBreakMode = .byWordWrapping
    configuration.titleAlignment = .leading
    configuration.contentInsets = NSDirectionalEdgeInsets(
        top: 10, leading: 16, bottom: 10, trailing: 16
    )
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
        top: 8, leading: 0, bottom: 8, trailing: 0
    )
    configuration.titleAlignment = .leading
    configuration.titleLineBreakMode = .byWordWrapping
    configuration.subtitleLineBreakMode = .byWordWrapping
    configuration.titlePadding = subtitle == nil ? 0 : 3
    if let subtitle {
        var titleAttributes = AttributeContainer()
        titleAttributes.font = scaledFont(.body)
        titleAttributes.foregroundColor = UIColor.label
        configuration.attributedTitle = AttributedString(title, attributes: titleAttributes)
        var subtitleAttributes = AttributeContainer()
        subtitleAttributes.font = subtitleFont ?? scaledFont(.caption1)
        subtitleAttributes.foregroundColor = UIColor.secondaryLabel
        configuration.attributedSubtitle = AttributedString(subtitle, attributes: subtitleAttributes)
    } else {
        configuration.title = title
        configuration.baseForegroundColor = .label
    }
    if chevron {
        configuration.image = UIImage(systemName: "chevron.right")
        configuration.imagePlacement = .trailing
        configuration.imagePadding = 8
        configuration.baseForegroundColor = .tertiaryLabel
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
