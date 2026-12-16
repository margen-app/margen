import Combine
import CoreData
import UIKit

// MARK: - Folio narration

/// Presentation of the reader's existing playback session. Returning dismisses
/// this screen without selecting a block or changing the saved position.
final class ReaderFolioViewController: UIViewController {
    private typealias Style = MargenTheme.Companion

    private let document: ReadingDocument
    private let onFollowChange: (Bool) -> Void
    private let titleLabel = UILabel()
    private let sourceLabel = UILabel()
    private let listening = MargiView(context: .listening)
    private let artwork = CompanionDocumentArtworkView()
    private let transport = ReaderPlayerBarView()
    private let errorRow = ReaderSpeechErrorRow()
    private let stoppedLabel = UILabel()
    private let followsSwitch = UISwitch()
    private let followsRow = UIStackView()
    private var state = ReaderBottomBarState.hidden
    private var section: String?
    private var followsNarration = false
    var onClose: (() -> Void)?

    init(document: ReadingDocument, onFollowChange: @escaping (Bool) -> Void) {
        self.document = document
        self.onFollowChange = onFollowChange
        super.init(nibName: nil, bundle: nil)
        title = "Narración"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityIdentifier = "reader.folio"
        view.backgroundColor = Style.canvas
        Style.styleNavigation(navigationItem)
        navigationItem.largeTitleDisplayMode = .never
        let close = UIBarButtonItem(
            image: UIImage(systemName: "chevron.left"), style: .plain, target: self, action: #selector(closeRequested)
        )
        close.accessibilityLabel = "Cerrar reproductor expandido"
        navigationItem.leftBarButtonItem = close

        Style.Typography.style(titleLabel, as: .largeTitle, weight: .bold)
        titleLabel.text = document.title
        titleLabel.numberOfLines = 0
        titleLabel.lineBreakMode = .byWordWrapping
        titleLabel.accessibilityIdentifier = "reader.folio.title"
        titleLabel.accessibilityTraits.insert(.header)

        Style.Typography.style(sourceLabel, as: .subheadline)
        sourceLabel.textColor = Style.muted
        sourceLabel.numberOfLines = 0
        sourceLabel.accessibilityIdentifier = "reader.folio.source"

        Style.Typography.style(stoppedLabel, as: .subheadline, weight: .semibold)
        stoppedLabel.text = "Narración detenida"
        stoppedLabel.textColor = Style.muted
        stoppedLabel.accessibilityIdentifier = "reader.folio.stopped"

        let returnButton = UIButton(configuration: Style.link("Volver al lector", symbol: "book"), primaryAction: UIAction {
            [weak self] _ in self?.onClose?()
        })
        returnButton.contentHorizontalAlignment = .leading
        returnButton.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        returnButton.accessibilityIdentifier = "reader.folio.return"
        transport.useFolioTransport()

        let stack = UIStackView(arrangedSubviews: [
            titleLabel, sourceLabel, makeScene(), transport, errorRow, stoppedLabel,
            makeFollowControl(), Style.divider(), returnButton,
        ])
        stack.axis = .vertical
        stack.spacing = 12
        stack.setCustomSpacing(3, after: titleLabel)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let scroll = UIScrollView()
        scroll.accessibilityIdentifier = "reader.folio.scroll"
        scroll.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scroll)
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -12),
            stack.widthAnchor.constraint(lessThanOrEqualTo: scroll.frameLayoutGuide.widthAnchor, constant: -32),
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: 580),
            stack.centerXAnchor.constraint(equalTo: scroll.contentLayoutGuide.centerXAnchor),
            scroll.contentLayoutGuide.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
        ])
        let preferredWidth = stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32)
        preferredWidth.priority = .defaultHigh
        preferredWidth.isActive = true
        render()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        stopListeningGesture()
    }

    @objc private func closeRequested() { onClose?() }

    private func makeScene() -> UIView {
        let scene = UIView()
        scene.accessibilityIdentifier = "reader.folio.scene"
        scene.layer.cornerCurve = .continuous
        MargenTheme.Interface.card(scene, fill: Style.warningFill, radius: 24)
        let shelf = UIView()
        shelf.backgroundColor = Style.formatTXT
        shelf.layer.cornerRadius = 24
        shelf.layer.cornerCurve = .continuous
        shelf.translatesAutoresizingMaskIntoConstraints = false
        shelf.accessibilityElementsHidden = true
        scene.addSubview(shelf)

        artwork.configure(document)
        artwork.translatesAutoresizingMaskIntoConstraints = false
        listening.translatesAutoresizingMaskIntoConstraints = false
        scene.addSubview(artwork)
        scene.addSubview(listening)
        let proportionalCover = artwork.widthAnchor.constraint(equalTo: scene.widthAnchor, multiplier: 0.36)
        proportionalCover.priority = .defaultHigh
        let paddedHeight = scene.heightAnchor.constraint(equalTo: artwork.heightAnchor, constant: 26)
        paddedHeight.priority = UILayoutPriority(749)
        NSLayoutConstraint.activate([
            proportionalCover, paddedHeight,
            scene.heightAnchor.constraint(greaterThanOrEqualToConstant: 166),
            scene.heightAnchor.constraint(lessThanOrEqualToConstant: 240),
            shelf.leadingAnchor.constraint(equalTo: scene.centerXAnchor),
            shelf.topAnchor.constraint(equalTo: scene.centerYAnchor),
            shelf.trailingAnchor.constraint(equalTo: scene.trailingAnchor),
            shelf.bottomAnchor.constraint(equalTo: scene.bottomAnchor),
            artwork.heightAnchor.constraint(equalTo: artwork.widthAnchor, multiplier: 1.40),
            artwork.heightAnchor.constraint(lessThanOrEqualToConstant: 210),
            artwork.leadingAnchor.constraint(equalTo: scene.leadingAnchor, constant: 16),
            artwork.centerYAnchor.constraint(equalTo: scene.centerYAnchor),
            artwork.topAnchor.constraint(greaterThanOrEqualTo: scene.topAnchor, constant: 12),
            artwork.bottomAnchor.constraint(lessThanOrEqualTo: scene.bottomAnchor, constant: -12),
            listening.leadingAnchor.constraint(equalTo: artwork.trailingAnchor, constant: 4),
            listening.trailingAnchor.constraint(equalTo: scene.trailingAnchor, constant: -8),
            listening.topAnchor.constraint(equalTo: scene.topAnchor, constant: 6),
            listening.bottomAnchor.constraint(equalTo: scene.bottomAnchor, constant: -6),
        ])
        return scene
    }

    private func makeFollowControl() -> UIView {
        let title = UILabel()
        Style.Typography.style(title, as: .subheadline, weight: .semibold)
        title.text = "Seguir la narración"
        title.numberOfLines = 0
        title.isAccessibilityElement = false

        let subtitle = UILabel()
        Style.Typography.style(subtitle, as: .footnote)
        subtitle.text = "Mueve el texto cuando avanza la voz."
        subtitle.textColor = Style.muted
        subtitle.numberOfLines = 0

        let copy = UIStackView(arrangedSubviews: [title, subtitle])
        copy.axis = .vertical
        copy.spacing = 2

        followsSwitch.setContentHuggingPriority(.required, for: .horizontal)
        followsSwitch.setContentCompressionResistancePriority(.required, for: .horizontal)
        followsSwitch.onTintColor = Style.olive
        followsSwitch.accessibilityLabel = "Seguir la narración"
        followsSwitch.accessibilityIdentifier = "reader.folio.follow"
        followsSwitch.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            followsNarration = followsSwitch.isOn
            onFollowChange(followsNarration)
        }, for: .valueChanged)

        let switchArea = UIStackView(arrangedSubviews: [followsSwitch, UIView()])
        switchArea.alignment = .center
        switchArea.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        let switchWidth = followsSwitch.frame(forAlignmentRect: CGRect(origin: .zero, size: followsSwitch.intrinsicContentSize)).width
        switchArea.widthAnchor.constraint(greaterThanOrEqualToConstant: ceil(switchWidth) + 2).isActive = true

        followsRow.addArrangedSubview(copy)
        followsRow.addArrangedSubview(switchArea)
        followsRow.spacing = 8
        updateFollowLayout()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: ReaderFolioViewController, _) in
            controller.updateFollowLayout()
        }
        return followsRow
    }

    private func updateFollowLayout() {
        let accessible = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        followsRow.axis = accessible ? .vertical : .horizontal
        followsRow.alignment = accessible ? .fill : .center
    }

    func configure(state: ReaderBottomBarState, section: String?, followsNarration: Bool) {
        self.state = state
        self.section = section
        self.followsNarration = followsNarration
        if isViewLoaded { render() }
    }

    private func render() {
        let source = state.player?.sourceLabel
        sourceLabel.text = [section, source].compactMap { $0 }.joined(separator: " · ")
        sourceLabel.isHidden = sourceLabel.text?.isEmpty != false
        transport.isHidden = state.player == nil
        if let player = state.player { transport.configure(player) }
        errorRow.isHidden = state.speechError == nil
        if let error = state.speechError { errorRow.configure(error) }
        stoppedLabel.isHidden = state.player != nil || state.speechError != nil
        followsSwitch.setOn(followsNarration, animated: false)
        listening.setContext(state.speechError == nil ? .listening : .reviewResult(hasMistakes: true), animated: false)
    }

    func updatePlayback(elapsed: TimeInterval, remaining: TimeInterval?) {
        guard isViewLoaded, !transport.isHidden else { return }
        transport.updatePlayback(elapsed: elapsed, remaining: remaining)
    }

    func playListeningGesture() { listening.play(.listening) }
    func stopListeningGesture() { listening.stopGesture() }
}
