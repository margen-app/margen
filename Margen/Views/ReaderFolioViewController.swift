import CoreData
import UIKit

final class ReaderFolioViewController: UIViewController {
    private typealias Style = MargenTheme.Companion

    private let document: ReadingDocument
    private let onFollowChange: (Bool) -> Void
    @IBOutlet private var closeButton: UIBarButtonItem!
    @IBOutlet private var titleLabel: UILabel!
    @IBOutlet private var sourceLabel: UILabel!
    @IBOutlet private var stoppedLabel: UILabel!
    @IBOutlet private var followsSwitch: UISwitch!
    @IBOutlet private var followsRow: UIStackView!
    @IBOutlet private var followTitle: UILabel!
    @IBOutlet private var followSubtitle: UILabel!
    @IBOutlet private var switchAreaWidth: NSLayoutConstraint!
    @IBOutlet private var scroll: UIScrollView!
    @IBOutlet private var stack: UIStackView!
    @IBOutlet private var scene: UIView!
    @IBOutlet private var shelf: UIView!
    @IBOutlet private var artworkHost: UIImageView!
    @IBOutlet private var listeningHost: UIImageView!
    @IBOutlet private var divider: UIView!
    @IBOutlet private var returnButton: UIButton!

    private let listening = MargiView(context: .listening)
    private let artwork = CompanionDocumentArtworkView()
    private let transport = ReaderPlayerBarView()
    private let errorRow = ReaderSpeechErrorRow()
    private var state = ReaderBottomBarState.hidden
    private var section: String?
    private var followsNarration = false
    var onClose: (() -> Void)?

    init(document: ReadingDocument, onFollowChange: @escaping (Bool) -> Void) {
        self.document = document
        self.onFollowChange = onFollowChange
        super.init(nibName: "ReaderFolioView", bundle: nil)
        title = "Narración"
    }

    init?(coder: NSCoder, document: ReadingDocument, onFollowChange: @escaping (Bool) -> Void) {
        self.document = document
        self.onFollowChange = onFollowChange
        super.init(coder: coder)
        title = "Narración"
    }

    static func fromStoryboard(document: ReadingDocument, onFollowChange: @escaping (Bool) -> Void) -> ReaderFolioViewController {
        UIStoryboard(name: "Narracion", bundle: nil)
            .instantiateViewController(identifier: "ReaderFolioViewController") { coder in
                ReaderFolioViewController(coder: coder, document: document, onFollowChange: onFollowChange)
            }
    }


    // Dependencies must be supplied by the typed creator above.
    required init?(coder: NSCoder) { return nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.accessibilityIdentifier = "reader.folio"
        view.backgroundColor = Style.canvas
        Style.styleNavigation(navigationItem)
        navigationItem.largeTitleDisplayMode = .never
        closeButton.accessibilityLabel = "Cerrar reproductor expandido"
        navigationItem.leftBarButtonItem = closeButton

        Style.Typography.style(titleLabel, as: .largeTitle, weight: .bold)
        titleLabel.textColor = .label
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

        returnButton.applyVillaSheetConfiguration(Style.link("Volver al lector", symbol: "book"))
        returnButton.contentHorizontalAlignment = .leading
        returnButton.accessibilityIdentifier = "reader.folio.return"
        scroll.accessibilityIdentifier = "reader.folio.scroll"
        divider.backgroundColor = Style.rule
        divider.isAccessibilityElement = false
        stack.setCustomSpacing(3, after: titleLabel)

        transport.useFolioTransport()
        // The display depends on the live audio player; it enters above its stopped state.
        let audioIndex = stack.arrangedSubviews.firstIndex(of: stoppedLabel) ?? 3
        stack.insertArrangedSubview(transport, at: audioIndex)
        stack.insertArrangedSubview(errorRow, at: audioIndex + 1)
        configureScene()
        configureFollowControl()
        render()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        stopListeningGesture()
    }

    @IBAction private func closeRequested() { onClose?() }

    private func configureScene() {
        scene.accessibilityIdentifier = "reader.folio.scene"
        scene.layer.cornerCurve = .continuous
        MargenTheme.Interface.card(scene, fill: Style.warningFill, radius: 24)
        shelf.backgroundColor = Style.formatTXT
        shelf.layer.cornerRadius = 24
        shelf.layer.cornerCurve = .continuous
        shelf.accessibilityElementsHidden = true

        artwork.configure(document)
        artworkHost.installVillaSheetContent(artwork)
        listeningHost.installVillaSheetContent(listening)
    }

    private func configureFollowControl() {
        Style.Typography.style(followTitle, as: .subheadline, weight: .semibold)
        followTitle.textColor = .label
        followTitle.isAccessibilityElement = false
        Style.Typography.style(followSubtitle, as: .footnote)
        followSubtitle.textColor = Style.muted

        followsSwitch.onTintColor = Style.olive
        followsSwitch.accessibilityLabel = "Seguir la narración"
        followsSwitch.accessibilityIdentifier = "reader.folio.follow"
        let switchWidth = followsSwitch.frame(forAlignmentRect: CGRect(origin: .zero, size: followsSwitch.intrinsicContentSize)).width
        switchAreaWidth.constant = ceil(switchWidth) + 2

        updateFollowLayout()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (controller: ReaderFolioViewController, _) in
            controller.updateFollowLayout()
        }
    }

    @IBAction private func followChanged() {
        followsNarration = followsSwitch.isOn
        onFollowChange(followsNarration)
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
