import UIKit

/// Presents the existing discrete reader settings and a small live sample.
/// ReaderSettings remains the owner of the persisted choices.
final class ReaderSettingsViewController: UIViewController, UITableViewDataSource {
    var onChange: ((ReaderSettings) -> Void)?

    private var settings: ReaderSettings
    private let defaults: UserDefaults
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private typealias Palette = MargenTheme.TabContent
    private typealias Interface = MargenTheme.Interface
    private typealias Style = MargenTheme.Companion

    private enum Section: Int, CaseIterable {
        case preview, layout, text, movement, guide, storage
    }

    init(settings: ReaderSettings, defaults: UserDefaults = .standard) {
        self.settings = settings
        self.defaults = defaults
        super.init(nibName: nil, bundle: nil)
        title = "Temas y ajustes"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        applyPaperChrome()
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Listo", primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })

        table.separatorStyle = .none
        table.cellLayoutMarginsFollowReadableWidth = true
        table.dataSource = self
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 98
        table.accessibilityIdentifier = "reader.settings"
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(table)
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        guard isViewLoaded, let previous else { return }
        if previous.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory
            || previous.userInterfaceStyle != traitCollection.userInterfaceStyle
            || previous.accessibilityContrast != traitCollection.accessibilityContrast {
            applyPaperChrome()
            table.reloadData()
        }
    }

    private func applyPaperChrome() {
        let (paper, ink) = colors(for: settings.theme)
        view.backgroundColor = paper
        table.backgroundColor = paper
        Interface.styleNavigation(navigationItem, background: paper, foreground: ink)
        navigationController?.navigationBar.tintColor = ink
    }

    func numberOfSections(in tableView: UITableView) -> Int { Section.allCases.count }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch Section(rawValue: section) {
        case .layout: "Papel y márgenes"
        case .text: "Tipografía"
        case .movement: "Navegación del texto"
        case .preview, .guide, .storage, .none: nil
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section) {
        case .text: 3
        case .layout: 2
        case .preview, .movement, .guide, .storage: 1
        case .none: 0
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch Section(rawValue: indexPath.section) {
        case .preview:
            return previewCell()
        case .text:
            switch indexPath.row {
            case 0:
                return choices("Fuente", id: "font", field: \.fontChoice,
                               values: ReaderSettings.FontChoice.allCases, name: { $0.displayName },
                               sample: { self.fontSample($0) })
            case 1:
                return choices("Tamaño del texto", id: "size", field: \.textSize,
                               values: ReaderSettings.TextSize.allCases, name: { $0.displayName })
            default:
                return choices("Interlineado", id: "spacing", field: \.spacing,
                               values: ReaderSettings.Spacing.allCases, name: { $0.displayName })
            }
        case .layout:
            if indexPath.row == 0 {
                return choices("Tema", id: "theme", field: \.theme,
                               values: ReaderSettings.Theme.allCases, name: { $0.displayName },
                               sample: { self.themeSample($0) })
            }
            return choices("Márgenes", id: "margins", field: \.margins,
                           values: ReaderSettings.Margins.allCases, name: { $0.displayName })
        case .movement:
            return choices("Pasar página", id: "movement", field: \.pageTurn,
                           values: ReaderSettings.PageTurn.allCases, name: { $0.displayName })
        case .guide:
            let toggle = UISwitch()
            toggle.accessibilityLabel = "Guía de línea"
            toggle.onTintColor = Style.olive
            toggle.isOn = settings.lineGuideEnabled
            toggle.addAction(UIAction { [weak self, weak toggle] _ in
                guard let self, let toggle else { return }
                settings.lineGuideEnabled = toggle.isOn
                apply()
            }, for: .valueChanged)
            let title = label("Guía de línea")
            title.isAccessibilityElement = false
            let header = UIStackView(arrangedSubviews: [title, toggle])
            header.alignment = .center
            header.spacing = 10
            return cell([header, label(
                "Resalta la línea que lees y atenúa el resto de la página. Ajustable con VoiceOver.", secondary: true
            )])
        case .storage:
            let button = UIButton(type: .system)
            button.configuration = Interface.action(
                "Borrar audio en caché", symbol: "trash", fill: Style.inset, foreground: Style.destructiveText
            )
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            button.addAction(UIAction { [weak self, weak button] _ in self?.confirmClearAudioCache(from: button) },
                             for: .primaryActionTriggered)
            return cell([label("Almacenamiento"), label(
                "Elimina el audio guardado en este iPhone. Puedes volver a preparar los fragmentos del libro.", secondary: true
            ), button])
        case nil:
            return UITableViewCell()
        }
    }

    private func apply(animatePreview: Bool = false) {
        settings.save(defaults: defaults)
        onChange?(settings)
        navigationController?.overrideUserInterfaceStyle = settings.interfaceStyle
        applyPaperChrome()
        if animatePreview, table.window != nil, !UIAccessibility.isReduceMotionEnabled {
            UIView.transition(
                with: table, duration: 0.15, options: [.transitionCrossDissolve, .allowUserInteraction]
            ) { self.table.reloadData() }
        } else {
            table.reloadData()
        }
    }

    private struct Sample {
        let font: UIFont
        let paper: UIColor
        let ink: UIColor
    }

    private func colors(for theme: ReaderSettings.Theme) -> (UIColor, UIColor) {
        var preview = settings
        preview.theme = theme
        let traits = preview.interfaceStyle == .unspecified
            ? traitCollection
            : UITraitCollection(traitsFrom: [traitCollection, UITraitCollection(userInterfaceStyle: preview.interfaceStyle)])
        return (
            preview.backgroundOverride ?? UIColor.systemBackground.resolvedColor(with: traits),
            UIColor.label.resolvedColor(with: traits)
        )
    }

    private func readingFont(_ choice: ReaderSettings.FontChoice, style: UIFont.TextStyle, scale: CGFloat = 1) -> UIFont {
        let base = UIFont.preferredFont(forTextStyle: style, compatibleWith: traitCollection)
        let descriptor = choice == .serif ? base.fontDescriptor.withDesign(.serif) : base.fontDescriptor
        return UIFont(descriptor: descriptor ?? base.fontDescriptor, size: base.pointSize * scale)
    }

    private func themeSample(_ theme: ReaderSettings.Theme) -> Sample {
        let (paper, ink) = colors(for: theme)
        return Sample(
            font: readingFont(settings.fontChoice, style: .title2, scale: settings.textSize.scale),
            paper: paper, ink: ink
        )
    }

    private func fontSample(_ choice: ReaderSettings.FontChoice) -> Sample {
        Sample(font: readingFont(choice, style: .title2), paper: colors(for: settings.theme).0, ink: colors(for: settings.theme).1)
    }

    private func previewCell() -> UITableViewCell {
        let (paper, ink) = colors(for: settings.theme)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = settings.spacing.lineSpacing
        let sample = UILabel()
        sample.numberOfLines = 0
        sample.attributedText = NSAttributedString(
            string: "Cada página deja espacio para una idea nueva.",
            attributes: [
                .foregroundColor: ink,
                .font: readingFont(settings.fontChoice, style: .body, scale: settings.textSize.scale),
                .paragraphStyle: paragraph,
            ]
        )
        sample.accessibilityIdentifier = "reader.settings.preview"
        let preview = UIStackView(arrangedSubviews: [sample])
        preview.axis = .vertical
        preview.isLayoutMarginsRelativeArrangement = true
        let margin = settings.margins.inset
        preview.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 16, leading: margin, bottom: 16, trailing: margin)
        Interface.card(preview, fill: paper, radius: 14)
        preview.layer.borderWidth = 1
        preview.layer.borderColor = ink.withAlphaComponent(0.35).cgColor
        return cell([label("Vista previa"), preview])
    }

    private func choices<Value: Equatable>(
        _ title: String,
        id: String,
        field: WritableKeyPath<ReaderSettings, Value>,
        values: [Value],
        name: (Value) -> String,
        sample: ((Value) -> Sample)? = nil
    ) -> UITableViewCell {
        // Keep margins on full-width rows. In particular, a selection icon
        // must not steal the space needed for «Normales» on compact phones.
        let singleColumn = id == "margins" || traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let columns = singleColumn ? 1 : 2
        let (currentPaper, currentInk) = colors(for: settings.theme)
        let rows = stride(from: 0, to: values.count, by: columns).map { start in
            let buttons = values[start..<min(start + columns, values.count)].enumerated().map { offset, value in
                let selected = value == settings[keyPath: field]
                let title = name(value)
                let visual = sample?(value)
                var config = Interface.action(
                    title,
                    symbol: selected && visual == nil ? "checkmark" : nil,
                    fill: visual?.paper ?? (selected ? Style.selection : currentPaper),
                    foreground: visual?.ink ?? (selected ? Style.text : currentInk)
                )
                config.cornerStyle = .fixed
                config.background.cornerRadius = visual == nil ? 10 : 12
                config.background.strokeColor = visual.map { selected ? $0.ink : $0.ink.withAlphaComponent(0.24) }
                    ?? (selected ? Style.marginal : Style.rule)
                config.background.strokeWidth = selected ? 2 : 1
                config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 6, bottom: 8, trailing: 6)
                config.titleAlignment = .center
                config.imagePadding = 5
                if visual == nil, id != "margins" { config.imagePlacement = .top }
                if let visual {
                    var attrs = AttributeContainer()
                    attrs.font = visual.font
                    config.titleTextAttributesTransformer = nil
                    config.attributedTitle = AttributedString("Aa", attributes: attrs)
                    config.subtitle = selected ? "✓ " + title : title
                    config.subtitleLineBreakMode = .byWordWrapping
                }
                let button = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in
                    guard let self, self.settings[keyPath: field] != value else { return }
                    self.settings[keyPath: field] = value
                    self.apply(animatePreview: id == "theme")
                })
                button.accessibilityLabel = title
                button.accessibilityIdentifier = "reader.settings.\(id).\(start + offset)"
                button.accessibilityTraits = selected ? [.button, .selected] : .button
                button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
                return button
            }
            let row = UIStackView(arrangedSubviews: buttons)
            row.distribution = .fillEqually
            row.spacing = 6
            return row
        }
        var content: [UIView] = [label(title)]
        content.append(contentsOf: rows)
        return cell(content)
    }

    private func label(_ text: String, secondary: Bool = false) -> UILabel {
        let label = UILabel()
        Palette.style(label, as: secondary ? .footnote : .headline, weight: secondary ? .regular : .bold)
        label.text = text
        let (_, ink) = colors(for: settings.theme)
        label.textColor = secondary ? ink.withAlphaComponent(0.78) : ink
        if !secondary { label.accessibilityTraits = .header }
        return label
    }

    private func cell(_ views: [UIView]) -> UITableViewCell {
        let cell = UITableViewCell()
        cell.selectionStyle = .none
        cell.backgroundColor = .clear
        let (_, ink) = colors(for: settings.theme)
        let rule = Style.divider()
        rule.backgroundColor = ink.withAlphaComponent(0.17)
        let stack = UIStackView(arrangedSubviews: views + [rule])
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        cell.contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 14),
            stack.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -14),
            stack.topAnchor.constraint(equalTo: cell.contentView.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor, constant: -12),
        ])
        return cell
    }

    // MARK: - Cached audio

    /// The one user-facing path to `SpeechAudioCache.clearAll()`: a
    /// confirmed destructive action. After the cache is emptied, prepared
    /// manifests are reconciled so no record keeps claiming audio that is
    /// no longer on the device; that audio is requested again only through
    /// each document's already-consented queue or a per-passage consent.
    private func confirmClearAudioCache(from button: UIButton?) {
        let alert = UIAlertController(
            title: "¿Borrar el audio en caché?",
            message: "Se eliminará de este iPhone el audio de fragmentos guardado en caché. Volver a escuchar un pasaje puede pedir tu permiso otra vez.",
            preferredStyle: .actionSheet
        )
        alert.addAction(UIAlertAction(title: "Borrar", style: .destructive) { [weak self] _ in
            self?.clearAudioCache()
        })
        alert.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
        if let popover = alert.popoverPresentationController, let button {
            popover.sourceView = button
            popover.sourceRect = button.bounds
        }
        present(alert, animated: true)
    }

    private func clearAudioCache() {
        SpeechAudioCache.clearAll()
        if let context = AppServices.context {
            BookAudioPreparation.reconcileMissingCachedAudio(context: context)
        }
    }
}
