import UIKit

/// Presents the existing discrete reader settings and a small live sample.
/// ReaderSettings remains the owner of the persisted choices.
final class ReaderSettingsViewController: UIViewController, UITableViewDataSource {
    var onChange: ((ReaderSettings) -> Void)?

    private var settings: ReaderSettings
    private let defaults: UserDefaults
    @IBOutlet private var table: UITableView!
    private typealias Palette = MargenTheme.TabContent
    private typealias Interface = MargenTheme.Interface
    private typealias Style = MargenTheme.Companion

    private enum Section: Int, CaseIterable {
        case preview, layout, text, movement, guide, storage
    }

    static func instantiate(settings: ReaderSettings, defaults: UserDefaults = .standard) -> ReaderSettingsViewController {
        UIStoryboard(name: "Ajustes", bundle: nil).instantiateViewController(identifier: "ReaderSettingsViewController") { coder in
            ReaderSettingsViewController(coder: coder, settings: settings, defaults: defaults)
        }
    }

    private init?(coder: NSCoder, settings: ReaderSettings, defaults: UserDefaults) {
        self.settings = settings
        self.defaults = defaults
        super.init(coder: coder)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { return nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        applyPaperChrome()
        table.cellLayoutMarginsFollowReadableWidth = true
        table.dataSource = self
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 98
        table.accessibilityIdentifier = "reader.settings"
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
            return previewCell(at: indexPath)
        case .text:
            switch indexPath.row {
            case 0:
                return choices(at: indexPath, "Fuente", id: "font", field: \.fontChoice,
                               values: ReaderSettings.FontChoice.allCases, name: { $0.displayName },
                               sample: { self.fontSample($0) })
            case 1:
                return choices(at: indexPath, "Tamaño del texto", id: "size", field: \.textSize,
                               values: ReaderSettings.TextSize.allCases, name: { $0.displayName })
            default:
                return choices(at: indexPath, "Interlineado", id: "spacing", field: \.spacing,
                               values: ReaderSettings.Spacing.allCases, name: { $0.displayName })
            }
        case .layout:
            if indexPath.row == 0 {
                return choices(at: indexPath, "Tema", id: "theme", field: \.theme,
                               values: ReaderSettings.Theme.allCases, name: { $0.displayName },
                               sample: { self.themeSample($0) })
            }
            return choices(at: indexPath, "Márgenes", id: "margins", field: \.margins,
                           values: ReaderSettings.Margins.allCases, name: { $0.displayName })
        case .movement:
            return choices(at: indexPath, "Pasar página", id: "movement", field: \.pageTurn,
                           values: ReaderSettings.PageTurn.allCases, name: { $0.displayName })
        case .guide:
            let cell = table.dequeueReusableCell(withIdentifier: "Guía", for: indexPath) as! ReaderSettingsGuideCell
            let (_, ink) = colors(for: settings.theme)
            cell.configure(ink: ink, isEnabled: settings.lineGuideEnabled) { [weak self] enabled in
                guard let self else { return }
                self.settings.lineGuideEnabled = enabled
                self.apply()
            }
            return cell
        case .storage:
            let cell = table.dequeueReusableCell(withIdentifier: "Almacenamiento", for: indexPath) as! ReaderSettingsStorageCell
            let (_, ink) = colors(for: settings.theme)
            cell.configure(ink: ink) { [weak self] button in self?.confirmClearAudioCache(from: button) }
            return cell
        case nil:
            return UITableViewCell()
        }
    }

    @IBAction private func closeSettings() { dismiss(animated: true) }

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

    private func previewCell(at indexPath: IndexPath) -> UITableViewCell {
        let (paper, ink) = colors(for: settings.theme)
        let cell = table.dequeueReusableCell(withIdentifier: "VistaPrevia", for: indexPath) as! ReaderSettingsPreviewCell
        cell.configure(paper: paper, ink: ink,
                       font: readingFont(settings.fontChoice, style: .body, scale: settings.textSize.scale),
                       lineSpacing: settings.spacing.lineSpacing, margin: settings.margins.inset)
        return cell
    }

    private func choices<Value: Equatable>(
        at indexPath: IndexPath,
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
        let cell = table.dequeueReusableCell(withIdentifier: "Opciones", for: indexPath) as! ReaderSettingsChoicesCell
        cell.configure(title: title, ink: currentInk, rows: rows)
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

/// Static cell structure is editable in Ajustes.storyboard; only variable
/// option controls are composed when the reader's settings are rendered.
class ReaderSettingsCell: UITableViewCell {
    @IBOutlet private var titleLabel: UILabel!
    @IBOutlet private var rule: UIView!

    func style(ink: UIColor, title: String? = nil) {
        if let title { titleLabel.text = title }
        MargenTheme.TabContent.style(titleLabel, as: .headline, weight: .bold)
        titleLabel.textColor = ink
        titleLabel.accessibilityTraits = .header
        rule.backgroundColor = ink.withAlphaComponent(0.17)
        backgroundColor = .clear
        selectionStyle = .none
    }

    func styleDetail(_ label: UILabel, ink: UIColor) {
        MargenTheme.TabContent.style(label, as: .footnote, weight: .regular)
        label.textColor = ink.withAlphaComponent(0.78)
    }
}

final class ReaderSettingsChoicesCell: ReaderSettingsCell {
    @IBOutlet private var rowsStack: UIStackView!

    func configure(title: String, ink: UIColor, rows: [UIView]) {
        style(ink: ink, title: title)
        rowsStack.arrangedSubviews.forEach { view in
            rowsStack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        rows.forEach(rowsStack.addArrangedSubview)
    }
}

final class ReaderSettingsPreviewCell: ReaderSettingsCell {
    @IBOutlet private var paperStack: UIStackView!
    @IBOutlet private var sample: UILabel!

    func configure(paper: UIColor, ink: UIColor, font: UIFont, lineSpacing: CGFloat, margin: CGFloat) {
        style(ink: ink)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        sample.attributedText = NSAttributedString(
            string: "Cada página deja espacio para una idea nueva.",
            attributes: [.foregroundColor: ink, .font: font, .paragraphStyle: paragraph]
        )
        sample.accessibilityIdentifier = "reader.settings.preview"
        paperStack.isLayoutMarginsRelativeArrangement = true
        paperStack.directionalLayoutMargins = .init(top: 16, leading: margin, bottom: 16, trailing: margin)
        MargenTheme.Interface.card(paperStack, fill: paper, radius: 14)
        paperStack.layer.borderWidth = 1
        paperStack.layer.borderColor = ink.withAlphaComponent(0.35).cgColor
    }
}

final class ReaderSettingsGuideCell: ReaderSettingsCell {
    @IBOutlet private var toggle: UISwitch!
    @IBOutlet private var detail: UILabel!
    private var onChange: ((Bool) -> Void)?

    func configure(ink: UIColor, isEnabled: Bool, onChange: @escaping (Bool) -> Void) {
        style(ink: ink)
        styleDetail(detail, ink: ink)
        let elements: [UIView] = [toggle, detail]
        contentView.accessibilityElements = elements
        toggle.accessibilityLabel = "Guía de línea"
        toggle.onTintColor = MargenTheme.Companion.olive
        toggle.isOn = isEnabled
        self.onChange = onChange
    }

    @IBAction private func changeGuide(_ sender: UISwitch) { onChange?(sender.isOn) }
}

final class ReaderSettingsStorageCell: ReaderSettingsCell {
    @IBOutlet private var detail: UILabel!
    @IBOutlet private var clearButton: UIButton!
    private var onClear: ((UIButton) -> Void)?

    func configure(ink: UIColor, onClear: @escaping (UIButton) -> Void) {
        style(ink: ink)
        styleDetail(detail, ink: ink)
        clearButton.configuration = MargenTheme.Interface.action(
            "Borrar audio en caché", symbol: "trash",
            fill: MargenTheme.Companion.inset, foreground: MargenTheme.Companion.destructiveText
        )
        self.onClear = onClear
    }

    @IBAction private func clearAudio(_ sender: UIButton) { onClear?(sender) }
}
