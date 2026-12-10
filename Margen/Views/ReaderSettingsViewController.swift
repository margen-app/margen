import UIKit

/// `Temas y ajustes`: the reader's appearance and movement options, Apple
/// Books style. Every choice persists locally and is restored on reopen, and
/// applying them never moves the reading anchor: the reader recomposes around
/// the saved block.
///
/// Only options the reader can honestly apply are offered: the page-turn
/// choices are the ones the paging-scroll-view renderer implements (slide,
/// fade, none) — no curl is promised, and Reduce Motion forces no animation.
/// Reflow controls apply to the reflowable surfaces; fixed-layout PDF pages
/// keep their original page view from the toolbar's PDF entry.
final class ReaderSettingsViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    var onChange: ((ReaderSettings) -> Void)?

    private var settings: ReaderSettings
    private let table = UITableView(frame: .zero, style: .insetGrouped)
    private let palette = MargenTheme.TabContent.self

    private enum Section: Int, CaseIterable {
        case preview
        case text
        case layout
        case movement
        case guide
        case storage
    }

    init(settings: ReaderSettings) {
        self.settings = settings
        super.init(nibName: nil, bundle: nil)
        title = "Temas y ajustes"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = palette.canvas
        MargenTheme.Interface.styleNavigation(navigationItem)
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Listo", primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })

        table.backgroundColor = palette.canvas
        table.separatorColor = palette.raisedSurface
        table.cellLayoutMarginsFollowReadableWidth = true
        table.dataSource = self
        table.delegate = self
        table.rowHeight = UITableView.automaticDimension
        table.estimatedRowHeight = 52
        table.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(table)
        NSLayoutConstraint.activate([
            table.topAnchor.constraint(equalTo: view.topAnchor),
            table.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            table.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            table.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
    }

    // MARK: - Rows

    private struct Row: Identifiable {
        enum Kind {
            case choice(title: String, options: [String], selectedIndex: Int, handler: (Int) -> Void)
            case toggle(title: String, isOn: Bool, note: String?, handler: (Bool) -> Void)
            case button(title: String, note: String?, destructive: Bool, handler: () -> Void)
        }
        let id = UUID()
        let kind: Kind
    }

    private func rows(for section: Section) -> [Row] {
        switch section {
        case .preview:
            return []
        case .text:
            return [
                Row(kind: .choice(
                    title: "Tamaño del texto",
                    options: ReaderSettings.TextSize.allCases.map(\.displayName),
                    selectedIndex: ReaderSettings.TextSize.allCases.firstIndex(of: settings.textSize) ?? 1,
                    handler: { [weak self] index in
                        self?.settings.textSize = ReaderSettings.TextSize.allCases[index]
                        self?.apply()
                    }
                )),
                Row(kind: .choice(
                    title: "Tipografía",
                    options: ReaderSettings.FontChoice.allCases.map(\.displayName),
                    selectedIndex: ReaderSettings.FontChoice.allCases.firstIndex(of: settings.fontChoice) ?? 0,
                    handler: { [weak self] index in
                        self?.settings.fontChoice = ReaderSettings.FontChoice.allCases[index]
                        self?.apply()
                    }
                )),
                Row(kind: .choice(
                    title: "Espaciado entre líneas",
                    options: ReaderSettings.Spacing.allCases.map(\.displayName),
                    selectedIndex: ReaderSettings.Spacing.allCases.firstIndex(of: settings.spacing) ?? 1,
                    handler: { [weak self] index in
                        self?.settings.spacing = ReaderSettings.Spacing.allCases[index]
                        self?.apply()
                    }
                )),
            ]
        case .layout:
            return [
                Row(kind: .choice(
                    title: "Tema",
                    options: ReaderSettings.Theme.allCases.map(\.displayName),
                    selectedIndex: ReaderSettings.Theme.allCases.firstIndex(of: settings.theme) ?? 0,
                    handler: { [weak self] index in
                        self?.settings.theme = ReaderSettings.Theme.allCases[index]
                        self?.apply()
                    }
                )),
                Row(kind: .choice(
                    title: "Márgenes",
                    options: ReaderSettings.Margins.allCases.map(\.displayName),
                    selectedIndex: ReaderSettings.Margins.allCases.firstIndex(of: settings.margins) ?? 1,
                    handler: { [weak self] index in
                        self?.settings.margins = ReaderSettings.Margins.allCases[index]
                        self?.apply()
                    }
                )),
            ]
        case .movement:
            return [
                Row(kind: .choice(
                    title: "Pasar página",
                    options: ReaderSettings.PageTurn.allCases.map(\.displayName),
                    selectedIndex: ReaderSettings.PageTurn.allCases.firstIndex(of: settings.pageTurn) ?? 0,
                    handler: { [weak self] index in
                        self?.settings.pageTurn = ReaderSettings.PageTurn.allCases[index]
                        self?.apply()
                    }
                )),
            ]
        case .guide:
            return [
                Row(kind: .toggle(
                    title: "Guía de línea",
                    isOn: settings.lineGuideEnabled,
                    note: "Resalta la línea que lees y atenúa el resto de la página. Ajustable con VoiceOver.",
                    handler: { [weak self] enabled in
                        self?.settings.lineGuideEnabled = enabled
                        self?.apply()
                    }
                )),
            ]
        case .storage:
            return [
                Row(kind: .button(
                    title: "Borrar audio en caché",
                    note: "Elimina de este iPhone el audio de fragmentos guardado en caché. Los libros con audio preparado quedan pendientes otra vez y podrás continuarlos.",
                    destructive: true,
                    handler: { [weak self] in self?.confirmClearAudioCache() }
                )),
            ]
        }
    }

    private func apply() {
        settings.save()
        onChange?(settings)
        table.reloadData()
    }

    // MARK: - Table

    func numberOfSections(in tableView: UITableView) -> Int {
        Section.allCases.count
    }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch Section(rawValue: section) {
        case .text: "Texto"
        case .layout: "Página"
        case .movement: "Movimiento"
        case .guide: "Lectura guiada"
        case .storage: "Almacenamiento"
        case .preview, .none: nil
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard let section = Section(rawValue: section) else { return 0 }
        return section == .preview ? 1 : rows(for: section).count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let section = Section(rawValue: indexPath.section) else {
            return UITableViewCell()
        }
        if section == .preview { return makePreviewCell() }
        let row = rows(for: section)[indexPath.row]
        let cell = UITableViewCell(style: .default, reuseIdentifier: "SettingsCell")
        cell.backgroundColor = palette.surface
        var configuration = UIListContentConfiguration.subtitleCell()
        configuration.textProperties.color = palette.text
        configuration.secondaryTextProperties.color = palette.secondaryText
        configuration.secondaryTextProperties.font = palette.font(.subheadline)
        configuration.textToSecondaryTextVerticalPadding = 3
        configuration.textProperties.numberOfLines = 0
        configuration.secondaryTextProperties.numberOfLines = 0
        configuration.textProperties.font = palette.font(.body)

        switch row.kind {
        case let .choice(title, options, selectedIndex, _):
            configuration.text = title
            configuration.secondaryText = options[selectedIndex]
            configuration.secondaryTextProperties.color = palette.accentText
            configuration.secondaryTextProperties.font = palette.font(.subheadline, weight: .bold)
            configuration.image = UIImage(systemName: "arrow.trianglehead.clockwise")
                ?? UIImage(systemName: "arrow.clockwise")
            configuration.imageProperties.tintColor = palette.accentText
            cell.contentConfiguration = configuration
            cell.accessibilityHint = "Cambia a la siguiente opción"
        case let .toggle(title, isOn, note, _):
            configuration.text = title
            if let note {
                configuration.secondaryText = note
                configuration.secondaryTextProperties.color = palette.secondaryText
            }
            cell.contentConfiguration = configuration
            let toggle = UISwitch()
            toggle.isOn = isOn
            toggle.onTintColor = palette.accentText
            toggle.addAction(UIAction { [weak self, weak toggle] _ in
                guard let self, let row = self.row(at: indexPath), case let .toggle(_, _, _, handler) = row.kind else { return }
                handler(toggle?.isOn ?? false)
            }, for: .valueChanged)
            toggle.accessibilityLabel = title
            cell.accessoryView = toggle
        case let .button(title, note, destructive, _):
            configuration.text = title
            if let note {
                configuration.secondaryText = note
                configuration.secondaryTextProperties.color = palette.secondaryText
            }
            if destructive {
                configuration.textProperties.color = .systemRed
                configuration.textProperties.font = palette.font(.body, weight: .semibold)
            }
            cell.contentConfiguration = configuration
            cell.accessoryView = nil
        }
        switch row.kind {
        case .choice, .button:
            // Cycling a choice row announces the new value through the cell;
            // a button row reads as a press target.
            cell.accessibilityTraits = .button
        case .toggle:
            break
        }
        return cell
    }

    private func makePreviewCell() -> UITableViewCell {
        let cell = UITableViewCell()
        cell.selectionStyle = .none
        let previewTraits = settings.interfaceStyle == .unspecified
            ? traitCollection : UITraitCollection(userInterfaceStyle: settings.interfaceStyle)
        cell.backgroundColor = settings.backgroundOverride ?? UIColor.systemBackground.resolvedColor(with: previewTraits)
        var configuration = UIListContentConfiguration.cell()
        let base = UIFont.preferredFont(forTextStyle: .title1, compatibleWith: traitCollection)
        let descriptor = settings.fontChoice == .serif ? base.fontDescriptor.withDesign(.serif) : base.fontDescriptor
        configuration.text = "Aa"
        configuration.textProperties.font = UIFont(
            descriptor: descriptor ?? base.fontDescriptor, size: base.pointSize * settings.textSize.scale
        )
        configuration.textProperties.color = UIColor.label.resolvedColor(with: previewTraits)
        configuration.secondaryText = "\(settings.fontChoice.displayName) · \(settings.theme.displayName)"
        configuration.secondaryTextProperties.font = palette.font(.footnote, weight: .semibold)
        configuration.secondaryTextProperties.color = UIColor.secondaryLabel.resolvedColor(with: previewTraits)
        cell.contentConfiguration = configuration
        cell.isAccessibilityElement = true
        cell.accessibilityLabel = "Vista previa"
        cell.accessibilityValue = configuration.secondaryText
        return cell
    }

    private func row(at indexPath: IndexPath) -> Row? {
        guard let section = Section(rawValue: indexPath.section) else { return nil }
        let sectionRows = rows(for: section)
        guard indexPath.row < sectionRows.count else { return nil }
        return sectionRows[indexPath.row]
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let row = row(at: indexPath) else { return }
        switch row.kind {
        case let .choice(_, options, selectedIndex, handler):
            let next = (selectedIndex + 1) % options.count
            handler(next)
        case .toggle:
            break
        case let .button(_, _, _, handler):
            handler()
        }
    }

    // MARK: - Cached audio

    /// The one user-facing path to `SpeechAudioCache.clearAll()`: a
    /// confirmed destructive action. After the cache is emptied, prepared
    /// manifests are reconciled so no record keeps claiming audio that is
    /// no longer on the device; that audio is requested again only through
    /// each document's already-consented queue or a per-passage consent.
    private func confirmClearAudioCache() {
        let alert = UIAlertController(
            title: "¿Borrar el audio en caché?",
            message: "Se eliminará de este iPhone el audio de fragmentos guardado en caché. Volver a escuchar un pasaje puede pedir tu permiso otra vez.",
            preferredStyle: .actionSheet
        )
        alert.addAction(UIAlertAction(title: "Borrar", style: .destructive) { [weak self] _ in
            self?.clearAudioCache()
        })
        alert.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
        present(alert, animated: true)
    }

    private func clearAudioCache() {
        SpeechAudioCache.clearAll()
        if let context = AppServices.context {
            BookAudioPreparation.reconcileMissingCachedAudio(context: context)
        }
    }
}
