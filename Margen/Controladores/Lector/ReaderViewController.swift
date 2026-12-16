import AVFoundation
import Combine
import CoreData
import NaturalLanguage
import os
import UIKit

/// Paragraph speech is projected onto every visible logical block it covers.
/// The ordinary scope keeps ranges relative to one source block.
struct ReaderSpeechMark {
    let blockID: ReadingBlockID
    let range: NSRange
    let wholeParagraph: Bool

    func range(in block: ReadingBlock) -> NSRange? {
        guard wholeParagraph else { return block.id == blockID ? range : nil }
        guard block.paragraphID == blockID.paragraphID else { return nil }
        let overlap = NSIntersectionRange(range, NSRange(
            location: block.startUTF16, length: block.endUTF16 - block.startUTF16
        ))
        return overlap.length > 0 ? NSRange(location: overlap.location - block.startUTF16, length: overlap.length) : nil
    }
}

/// **Lector**: the open document in the default vertical **scroll** mode or
/// the horizontal, full-page **pages** mode, with per-block actions that stay
/// hidden until the reader taps a block, the Apple Books-style player bar,
/// the section and page cue, and the paragraph-help, index, Repaso, and PDF
/// support sheets. View models, persistence, import, and providers are
/// reused unchanged from the previous interface.
final class ReaderViewController: UIViewController {
    private static let timing = OSLog(subsystem: "Margen", category: .pointsOfInterest)
    private static let positionLog = Logger(subsystem: "Margen", category: "ReaderPosition")
    private var audioStart: OSSignpostID?
    private var reportedFirstPage = false
    private var speechRenderScheduled = false
    private var modelRenderScheduled = false
    private var documentRefreshScheduled = false
    private var lastSpeechPresentation: SpeechPresentation?
    private var lastHighlightRange: NSRange?

    private struct SpeechPresentation: Equatable {
        let block: ReadingBlockID?
        let loading: Bool
        let playing: Bool
        let finished: Bool
        let canSkipBack: Bool
        let canSkipForward: Bool
        let speed: Double
        let provider: ParagraphSpeech.Mode
        let error: String?
    }

    /// The last playback the reader asked for, so a failed request can be
    /// retried on the exact same fragment and through the same consent.
    private struct SpeechRequest {
        let block: ReadingBlock
        let text: String
        let highlightOffset: Int
        let cloud: Bool
        let wholeParagraph: Bool
    }

    /// Everything that changes the composed pages: the resident window and
    /// the page geometry.
    private struct PageSignature: Equatable {
        let first: ReadingBlockID?
        let last: ReadingBlockID?
        let count: Int
        let width: CGFloat
        let height: CGFloat
        let safeHeight: CGFloat
        /// Bumped by document reloads, so a text replacement that keeps the
        /// same block identities still recomposes.
        let version: Int
    }

    /// Everything that changes the scroll table's rows. Scroll events change
    /// the saved position constantly; reloading the table for those would
    /// interrupt the reader, so only real window changes reload it.
    private struct ScrollSignature: Equatable {
        let first: ReadingBlockID?
        let last: ReadingBlockID?
        let count: Int
        let version: Int
    }

    private enum DisplayMode: String {
        case scroll
        case page
    }

    let documentID: UUID
    let initialParagraphID: UUID?
    let client: ReaderAPI
    /// A citation reader opened above Repaso never offers the Repaso shortcut
    /// again, so the same result stays one Back away.
    let showsRepasoShortcut: Bool
    /// Opt-in activity recording. Nil for guests, tests, and readers who did
    /// not enable statistics, so it never affects reading.
    private let analytics: AnalyticsService?

    private let model = ReaderViewModel()
    private var previousBarTint: UIColor?
    private var hasReaderBarTint = false
    private let speech: ParagraphSpeech
    private let annotationsStore = AnnotationsStore()
    private let lineGuide = LineGuideController()
    private let selectionBar = SelectionActionsBar()
    @IBOutlet private var selectionDock: UIStackView!
    @IBOutlet private var emptySelectionDock: NSLayoutConstraint!
    /// Selection the reader had before opening a sheet; help and search
    /// return to the same passage.
    private var selectionActions: SelectionActions?

    // Activity intervals: visual reading time while the reader is visible in
    // the foreground and effective playback time. They are reported
    // separately; no combined reading+listening total is derived, so
    // overlapping minutes are never double counted.
    private let activitySessionID = UUID()
    private var readingIntervalStartedAt: Date?
    private var readingConsent: AnalyticsService.ActivityConsent?
    private var readingIntervalTimer: Timer?
    private var listeningIntervalStartedAt: Date?
    private var listeningConsent: AnalyticsService.ActivityConsent?
    private var listeningEngine: VoiceEngine?
    private var isReaderVisible = false

    private var displayMode: DisplayMode {
        DisplayMode(rawValue: UserDefaults.standard.string(forKey: Self.displayModeKey) ?? "") ?? .scroll
    }
    private static let displayModeKey = "readerDisplayMode"
    private static let speechVoiceKey = "readerSpeechVoiceChoice"
    private static let followsNarrationKey = "readerFollowsNarration"

    /// The last voice the reader chose ("device" or "cloud"), so the Escuchar
    /// menu keeps it one tap away.
    private var preferredSpeechVoice: String {
        get { UserDefaults.standard.string(forKey: Self.speechVoiceKey) ?? "device" }
        set { UserDefaults.standard.set(newValue, forKey: Self.speechVoiceKey) }
    }

    private var readerSettings = ReaderSettings.load()

    private var selectedBlockID: ReadingBlockID?
    private var pages: [ReaderPage] = []
    private var visiblePageIndex = 0
    private var modeTransition: UUID?
    private var pageAnchor: ReaderPageID?
    private var annotationReturnAnchor: (block: ReadingBlockID, page: ReaderPageID?)?
    private var lastSpeechRequest: SpeechRequest?
    private var narrationStartBlockID: ReadingBlockID?
    private var narrationOrigin: (id: ReadingBlockID, offset: Int)?
    private weak var folio: ReaderFolioViewController?
    private var wantsListeningGesture = false
    private var isFindingNarration = false
    private var speechTask: Task<Void, Never>?
    private var helpReturnBlockID: ReadingBlockID?
    private weak var helpReturnButton: UIView?
    private var notice: String?
    private var isSchedulingReminder = false
    private var lastImportCompleted: Int?
    private var lastReportedTopBlock: ReadingBlockID?
    private var lastScrollViewportHeight: CGFloat?
    private var lastPageSignature: PageSignature?
    private var lastScrollSignature: ScrollSignature?
    private var lastHandledScrollRequest: ReaderViewModel.BlockScrollRequest?
    private var lastShownModelError: String?
    /// Section count the toolbar last rendered. An import in progress can
    /// grow `model.sections` without the title ever changing, and the Índice
    /// button must wake up when it does.
    private var lastToolbarSectionCount: Int?
    private var lastToolbarHasPosition = false

    // Views
    @IBOutlet private var containerView: UIView!
    @IBOutlet private var tableView: UITableView!
    @IBOutlet private var pager: PagedReaderView!
    @IBOutlet private var errorStack: UIStackView!
    @IBOutlet private var errorIcon: UIImageView!
    @IBOutlet private var errorTitle: UILabel!
    @IBOutlet private var errorMessage: UILabel!
    @IBOutlet private var bottomBar: ReaderBottomBarView!
    @IBOutlet private var modeItem: UIBarButtonItem!
    @IBOutlet private var contentsItem: UIBarButtonItem!
    @IBOutlet private var optionsItem: UIBarButtonItem!
    private var footerView = ReaderFooterView()
    private var cancellables: Set<AnyCancellable> = []
    private var contextObserver: NSObjectProtocol?
    private var isApplyingReload = false

    private init?(coder: NSCoder, documentID: UUID, initialParagraphID: UUID?, client: ReaderAPI,
                  showsRepasoShortcut: Bool, analytics: AnalyticsService?, speech: ParagraphSpeech?) {
        self.documentID = documentID
        self.initialParagraphID = initialParagraphID
        self.client = client
        self.showsRepasoShortcut = showsRepasoShortcut
        self.analytics = analytics
        self.speech = speech ?? ParagraphSpeech()
        super.init(coder: coder)
        hidesBottomBarWhenPushed = true
    }

    required init?(coder: NSCoder) { return nil }

    static func instantiate(
        documentID: UUID,
        initialParagraphID: UUID? = nil,
        client: ReaderAPI,
        showsRepasoShortcut: Bool = true,
        analytics: AnalyticsService? = nil,
        speech: ParagraphSpeech? = nil
    ) -> ReaderViewController {
        UIStoryboard(name: "Lector", bundle: nil).instantiateViewController(identifier: "ReaderViewController") { coder in
            ReaderViewController(coder: coder, documentID: documentID, initialParagraphID: initialParagraphID,
                                 client: client, showsRepasoShortcut: showsRepasoShortcut,
                                 analytics: analytics, speech: speech)
        }
    }

    deinit {
        contextObserver.map { NotificationCenter.default.removeObserver($0) }
    }

    // MARK: - Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        let trace = OSSignpostID(log: Self.timing)
        os_signpost(.begin, log: Self.timing, name: "Reader setup", signpostID: trace)
        defer { os_signpost(.end, log: Self.timing, name: "Reader setup", signpostID: trace) }
        view.backgroundColor = .systemBackground
        navigationItem.backButtonDisplayMode = .minimal
        navigationItem.largeTitleDisplayMode = .never
        configureReadingSurfaces()
        installSelectionBar()
        installLineGuide()
        bindModel()
        bindSpeech()
        bindActivity()
        observeContextSaves()

        guard let context = AppServices.context else { return }
        model.start(context: context, documentID: documentID, initialParagraphID: initialParagraphID)
        annotationsStore.start(context: context, documentID: documentID)
        applyReaderSettings(animated: false)
        renderContent(animated: false)
        renderFooter()
        bottomBar.configure(state: bottomBarState())
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if let stack = navigationController?.viewControllers,
           let index = stack.firstIndex(where: { $0 === self }), index > stack.startIndex {
            stack[index - 1].navigationItem.backButtonDisplayMode = .minimal
        }
        if let bar = navigationController?.navigationBar, !hasReaderBarTint {
            previousBarTint = bar.tintColor
            hasReaderBarTint = true
            bar.tintColor = readerChromeColor(.label)
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        pager.cancelPageTurn()
        if hasReaderBarTint {
            navigationController?.navigationBar.tintColor = previousBarTint
            hasReaderBarTint = false
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isReaderVisible = true
        beginReadingIntervalIfNeeded()
    }

    /// Applies the persisted reader preferences to the live surface: theme,
    /// page-turn animation, and a fresh composition for the new typography.
    /// The reading anchor survives every change because recomposition keeps
    /// the current block.
    private func applyReaderSettings(animated: Bool) {
        readerSettings = ReaderSettings.load()
        view.backgroundColor = readerSettings.backgroundOverride ?? .systemBackground
        view.overrideUserInterfaceStyle = readerSettings.interfaceStyle
        tableView.backgroundColor = readerSettings.backgroundOverride ?? .clear
        pager.paperColor = readerSettings.backgroundOverride ?? readerChromeColor(.systemBackground)
        updateNavigationAppearance()
        if hasReaderBarTint {
            navigationController?.navigationBar.tintColor = readerChromeColor(.label)
        }
        renderToolbar()
        pager.turnStyle = readerSettings.effectivePageTurn
        lineGuide.paperColor = readerSettings.backgroundOverride ?? .systemBackground
        lineGuide.setEnabled(readerSettings.lineGuideEnabled)
        lastPageSignature = nil
        lastScrollSignature = nil
        reloadVisibleBlocks()
        renderContent(animated: animated)
        bottomBar.configure(state: bottomBarState())
        lineGuide.refresh()
    }

    private func installSelectionBar() {
        selectionBar.translatesAutoresizingMaskIntoConstraints = false
        // Keeping the selection row outside the text viewport prevents it
        // from covering the current line or the page indicator.
        selectionDock.axis = .vertical
        selectionDock.isLayoutMarginsRelativeArrangement = true
        selectionDock.directionalLayoutMargins = .init(top: 0, leading: 16, bottom: 0, trailing: 16)
        selectionDock.accessibilityIdentifier = "reader.selection.dock"
        emptySelectionDock.isActive = true
    }

    private func installLineGuide() {
        lineGuide.install(in: containerView)
        lineGuide.setEnabled(readerSettings.lineGuideEnabled)
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        isReaderVisible = false
        endReadingInterval()
        if isMovingFromParent || isBeingDismissed || navigationController?.isBeingDismissed == true
            || (navigationController != nil && navigationController?.topViewController !== self) {
            endListeningInterval()
            stopSpeech()
        }
        if folio == nil { hideSelectionBar() }
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        if parent == nil { stopSpeech() }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard isViewLoaded else { return }
        let textSizeChanged = previousTraitCollection?.preferredContentSizeCategory
            != traitCollection.preferredContentSizeCategory
        let contrastChanged = previousTraitCollection?.accessibilityContrast != traitCollection.accessibilityContrast
        if textSizeChanged || contrastChanged { updateNavigationAppearance() }
        if contrastChanged, readerSettings.interfaceStyle != .unspecified {
            pager.paperColor = readerSettings.backgroundOverride ?? readerChromeColor(.systemBackground)
            let tint = readerChromeColor(.label)
            if hasReaderBarTint { navigationController?.navigationBar.tintColor = tint }
            navigationItem.rightBarButtonItems?.forEach { $0.tintColor = tint }
        }
        if textSizeChanged {
            // Font metrics changed: both the scroll rows and the page
            // estimates need a fresh pass.
            lastPageSignature = nil
            lastScrollSignature = nil
            reloadVisibleBlocks()
        }
    }

    // MARK: - Layout

    private func configureReadingSurfaces() {
        tableView.separatorStyle = .none
        tableView.backgroundColor = .clear
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 80
        tableView.keyboardDismissMode = .onDrag
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(ReaderBlockCell.self, forCellReuseIdentifier: ReaderBlockCell.reuseIdentifier)
        tableView.tableFooterView = footerView
        pager.onPageChange = { [weak self] change in self?.handlePageChange(change) }
        pager.onPageTurnCancelled = { [weak self] in self?.view.setNeedsLayout() }
        pager.onPageSwipe = { [weak self] direction in self?.flipPage(by: direction) }
        pager.onBlockTap = { [weak self] block, kind in
            guard kind != .image else { return }
            self?.selectBlock(block)
        }
        pager.onSelectParagraph = { [weak self] block in self?.selectParagraph(containing: block) }
        errorStack.axis = .vertical
        errorStack.alignment = .center
        errorStack.spacing = MargenTheme.Spacing.m
        errorStack.isHidden = true
        errorTitle.font = MargenTheme.sans(.title3, weight: .semibold)
        errorTitle.textAlignment = .center
        errorTitle.adjustsFontForContentSizeCategory = true
        errorMessage.font = MargenTheme.sans(.subheadline)
        errorMessage.textColor = .secondaryLabel
        errorMessage.textAlignment = .center
        errorMessage.numberOfLines = 0
        errorMessage.adjustsFontForContentSizeCategory = true

        let tableBackgroundTap = UITapGestureRecognizer(target: self, action: #selector(backgroundTapped(_:)))
        tableBackgroundTap.cancelsTouchesInView = false
        tableView.addGestureRecognizer(tableBackgroundTap)
        pager.onSurfaceTap = { [weak self] point in
            guard let self else { return }
            self.flipPage(at: point, in: self.pager.bounds.size)
        }
        pager.onSelectionChanged = { [weak self] block, range in
            guard let self else { return }
            if let range { self.showSelectionActions(for: block, blockRange: range) }
            else if self.selectionActions?.block.id == block.id { self.hideSelectionBar() }
        }
    }

    private func bindModel() {
        model.objectWillChange
            .sink { [weak self] _ in
                guard let self, !self.modelRenderScheduled else { return }
                self.modelRenderScheduled = true
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.modelRenderScheduled = false
                    self.modelDidChange()
                }
            }
            .store(in: &cancellables)

        AppServices.importer?.$job
            .receive(on: DispatchQueue.main)
            .sink { [weak self] job in
                guard let self else { return }
                let completed = job?.documentID == self.documentID ? job?.completed : nil
                if completed != self.lastImportCompleted {
                    self.lastImportCompleted = completed
                    self.scheduleDocumentRefresh()
                }
            }
            .store(in: &cancellables)
    }

    private func bindSpeech() {
        // AV publishes elapsed, remaining, highlight and state separately.
        // Settle the burst once on main, and only rebuild menus when their
        // presentation changes. Position ticks still update the readouts.
        speech.objectWillChange
            .sink { [weak self] _ in
                guard let self, !self.speechRenderScheduled else { return }
                self.speechRenderScheduled = true
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.speechRenderScheduled = false
                    self.renderSpeech()
                }
            }
            .store(in: &cancellables)
    }

    private func renderSpeech() {
        let current = SpeechPresentation(
            block: speech.activeBlockID, loading: speech.isLoading || isFindingNarration, playing: speech.isPlaying,
            finished: speech.isFinished, canSkipBack: speech.canSkipBack, canSkipForward: speech.canSkipForward,
            speed: speech.speed, provider: speech.mode, error: speech.errorMessage
        )
        let change = lastSpeechPresentation != current
        if change {
            if current.loading && lastSpeechPresentation?.loading != true {
                os_signpost(.event, log: Self.timing, name: "Reader audio controls ready")
            }
            lastSpeechPresentation = current
            let state = bottomBarState()
            bottomBar.configure(state: state)
            folio?.configure(state: state, section: audibleSectionTitle, followsNarration: followsNarration)
            if current.playing && current.error == nil, wantsListeningGesture {
                wantsListeningGesture = false
                if let folio { folio.playListeningGesture() }
                else { bottomBar.playListeningGesture() }
            } else if !current.playing || current.error != nil {
                bottomBar.stopListeningGesture()
                folio?.stopListeningGesture()
            }
        }
        if change || lastHighlightRange != speechHighlightRange {
            lastHighlightRange = speechHighlightRange
            updateSpeechHighlights()
        }
        bottomBar.updatePlayback(elapsed: speech.elapsed, remaining: speech.remaining)
        folio?.updatePlayback(elapsed: speech.elapsed, remaining: speech.remaining)
        if current.playing || current.error != nil { endAudioTiming() }
        if current.playing && change {
            os_signpost(.event, log: Self.timing, name: "Reader audio playing state")
        }
    }

    private func bindActivity() {
        model.$document
            .receive(on: DispatchQueue.main)
            .sink { [weak self] document in
                guard document != nil else { return }
                self?.beginReadingIntervalIfNeeded()
            }
            .store(in: &cancellables)

        speech.$isPlaying
            .receive(on: DispatchQueue.main)
            .sink { [weak self] playing in
                guard let self else { return }
                if playing {
                    self.beginListeningIntervalIfNeeded()
                } else {
                    self.endListeningInterval()
                }
            }
            .store(in: &cancellables)

        speech.$mode
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.speech.isPlaying else { return }
                // A mode switch starts a new engine interval.
                self.endListeningInterval()
                self.beginListeningIntervalIfNeeded()
            }
            .store(in: &cancellables)

        NotificationCenter.default
            .publisher(for: UIApplication.didBecomeActiveNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.isReaderVisible else { return }
                self.beginReadingIntervalIfNeeded()
                self.beginListeningIntervalIfNeeded()
            }
            .store(in: &cancellables)

        for name in [UIApplication.willResignActiveNotification, UIApplication.didEnterBackgroundNotification] {
            NotificationCenter.default
                .publisher(for: name)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in
                    self?.endReadingInterval()
                    self?.endListeningInterval()
                }
                .store(in: &cancellables)
        }

        // A phone call or another audio interruption ends effective playback.
        NotificationCenter.default
            .publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                guard let self,
                      let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                      let type = AVAudioSession.InterruptionType(rawValue: raw)
                else { return }
                switch type {
                case .began:
                    self.endListeningInterval()
                case .ended:
                    self.beginListeningIntervalIfNeeded()
                @unknown default:
                    break
                }
            }
            .store(in: &cancellables)
    }

    // MARK: - Activity intervals

    private func beginReadingIntervalIfNeeded() {
        guard isReaderVisible,
              analytics != nil,
              readingIntervalStartedAt == nil,
              model.document != nil
        else { return }
        readingIntervalStartedAt = Date()
        readingConsent = analytics?.activityConsent
        let timer = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.rollReadingInterval()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        readingIntervalTimer = timer
    }

    private func rollReadingInterval() {
        guard let startedAt = readingIntervalStartedAt else { return }
        let now = Date()
        readingIntervalStartedAt = now
        recordReadingInterval(startedAt: startedAt, endedAt: now)
        readingConsent = analytics?.activityConsent
    }

    private func endReadingInterval() {
        readingIntervalTimer?.invalidate()
        readingIntervalTimer = nil
        guard let startedAt = readingIntervalStartedAt else { return }
        readingIntervalStartedAt = nil
        recordReadingInterval(startedAt: startedAt, endedAt: Date())
        readingConsent = nil
    }

    private func recordReadingInterval(startedAt: Date, endedAt: Date) {
        guard let document = model.document else { return }
        analytics?.recordReadingInterval(
            sessionID: activitySessionID,
            format: document.format,
            startedAt: startedAt,
            endedAt: endedAt,
            documentID: document.id,
            startedWith: readingConsent
        )
    }

    private func beginListeningIntervalIfNeeded() {
        guard analytics != nil,
              listeningIntervalStartedAt == nil,
              speech.isPlaying,
              model.document != nil
        else { return }
        listeningIntervalStartedAt = Date()
        listeningConsent = analytics?.activityConsent
        listeningEngine = speech.mode == .cloud ? .deepgram : .native
    }

    private func endListeningInterval() {
        guard let startedAt = listeningIntervalStartedAt else { return }
        listeningIntervalStartedAt = nil
        defer {
            listeningEngine = nil
            listeningConsent = nil
        }
        guard let engine = listeningEngine, let document = model.document else { return }
        analytics?.recordListeningInterval(
            sessionID: activitySessionID,
            format: document.format,
            voiceEngine: engine,
            startedAt: startedAt,
            endedAt: Date(),
            documentID: document.id,
            startedWith: listeningConsent
        )
    }

    private func observeContextSaves() {
        guard let context = AppServices.context else { return }
        contextObserver = NotificationCenter.default.addObserver(
            forName: NSManagedObjectContext.didMergeChangesObjectIDsNotification,
            object: context,
            queue: .main
        ) { [weak self] notification in
            guard let self, let document = self.model.document else { return }
            let updated = notification.userInfo?[NSManagedObjectContext.NotificationKey.updatedObjectIDs.rawValue]
                as? Set<NSManagedObjectID>
            guard updated?.contains(document.objectID) == true else { return }
            self.scheduleDocumentRefresh()
        }
    }

    private func scheduleDocumentRefresh() {
        guard !documentRefreshScheduled else { return }
        documentRefreshScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.documentRefreshScheduled = false
            self.model.reloadDocument()
            self.annotationsStore.refresh()
        }
    }

    // MARK: - Rendering

    private func modelDidChange() {
        if navigationItem.title != model.document?.title
            || lastToolbarSectionCount != model.sections.count
            || lastToolbarHasPosition != (model.currentBlockID != nil) {
            renderToolbar()
        }
        renderContent(animated: true)
        renderFooter()
        bottomBar.configure(state: bottomBarState())
        presentModelErrorIfNeeded()
    }

    /// Surfaces a model failure (a save or a window load) the same way the
    /// previous alert did, once per distinct message, and never on top of a
    /// sheet the reader already has open.
    private func presentModelErrorIfNeeded() {
        guard let error = model.errorMessage else {
            lastShownModelError = nil
            return
        }
        guard error != lastShownModelError,
              notice == nil,
              view.window != nil,
              presentedViewController == nil else { return }
        lastShownModelError = error
        presentNotice()
    }
    private func renderContent(animated: Bool) {
        tableView.isHidden = displayMode == .page
        pager.isHidden = displayMode == .scroll
        errorIcon.isHidden = true
        errorTitle.isHidden = true
        errorMessage.isHidden = true

        if model.document == nil, let message = model.errorMessage {
            // The document could not be opened; the toolbar alert carries the
            // same message for the reader.
            errorIcon.image = UIImage(systemName: "doc.questionmark")
            errorIcon.tintColor = .secondaryLabel
            errorTitle.text = "No se pudo abrir el documento"
            errorMessage.text = message
            [errorIcon, errorTitle, errorMessage].forEach {
                $0.isHidden = false
            }
            tableView.isHidden = true
            pager.isHidden = true
            return
        }

        if displayMode == .scroll {
            let items = displayItems()
            let signature = scrollSignature(for: items)
            if signature != lastScrollSignature {
                let frontShifted = lastScrollSignature?.first != nil
                    && lastScrollSignature?.first != signature.first
                lastScrollSignature = signature
                isApplyingReload = true
                tableView.reloadData()
                isApplyingReload = false
                tableView.tableFooterView = footerView
                // Dropping paragraphs from the front shifts every row; keep
                // the block the reader was on at the top. Appends leave the
                // offsets valid, so they must not jump the page. A pending
                // explicit request (jump, mode switch, window prepend)
                // scrolls itself and takes precedence.
                let hasPendingRequest = model.blockScrollRequest != lastHandledScrollRequest
                let anchor = lastReportedTopBlock ?? model.currentBlockID
                if frontShifted, !hasPendingRequest, let anchor,
                   let index = items.firstIndex(where: { $0.id == anchor }) {
                    tableView.scrollToRow(
                        at: IndexPath(row: index, section: 0),
                        at: .top,
                        animated: false
                    )
                }
            }
            scrollToRequestedBlock()
        } else {
            recomposePagesIfChanged()
            realignPagesWithAnchor()
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        fitFooterToContent()
        if displayMode == .page {
            recomposePagesIfChanged()
        } else {
            scrollToRequestedBlock()
        }
        lineGuide.refresh()
        if !reportedFirstPage, view.window != nil,
           (displayMode == .page ? !pages.isEmpty : !tableView.visibleCells.isEmpty) {
            reportedFirstPage = true
            os_signpost(.event, log: Self.timing, name: "First reading content laid out")
        }
    }

    /// Composes pages again only when the resident window or the page
    /// geometry actually changed, like the previous page-signature task.
    private func recomposePagesIfChanged() {
        guard displayMode == .page else { return }
        let width = pager.bounds.width
        let safeHeight = view.safeAreaLayoutGuide.layoutFrame.height
        // A turn holds its composition through intermediate layouts. A new
        // viewport cancels the turn and rebuilds from the last valid anchor.
        if pager.hasPageTurnInProgress, let previous = lastPageSignature,
           previous.width == width, previous.safeHeight == safeHeight { return }
        let items = model.displayItems()
        let controlsArePresent = speech.activeBlockID != nil || isFindingNarration || speech.errorMessage != nil
            || selectedBlockID != nil || selectionActions != nil
        let height: CGFloat
        if controlsArePresent, let previous = lastPageSignature,
           previous.width == width, previous.safeHeight == safeHeight {
            // The player changes the visible area, not where the book's
            // page starts. The page can scroll vertically while obscured.
            height = previous.height
        } else if controlsArePresent {
            height = max(pager.bounds.height, safeHeight - bottomBar.indicatorHeight)
        } else {
            height = pager.bounds.height
        }
        let signature = PageSignature(
            first: items.first?.id,
            last: items.last?.id,
            count: items.count,
            width: width,
            height: height,
            safeHeight: safeHeight,
            version: model.tailVersion
        )
        guard signature != lastPageSignature else { return }
        lastPageSignature = signature
        guard width > 40, height > 80, pager.bounds.height > 1 else {
            lastPageSignature = nil
            return
        }
        let trace = OSSignpostID(log: Self.timing)
        os_signpost(.begin, log: Self.timing, name: "Compose visible reading window", signpostID: trace)
        defer { os_signpost(.end, log: Self.timing, name: "Compose visible reading window", signpostID: trace) }
        pages = ReaderPageLayout.pages(for: items, width: width, height: height, margins: readerSettings.margins)
        visiblePageIndex = targetPageIndex() ?? 0
        pager.recompose(pages: pages, anchor: visiblePageIndex, annotationsByBlock: annotationRangesByBlock())
        updateSpeechHighlights()
    }

    /// Block-local annotation ranges for the resident window, so highlights
    /// and notes render on composed pages as well as scroll rows. Stale
    /// marks (quotes that no longer match the source) stay out of the
    /// rendering.
    private func annotationRangesByBlock() -> [ReadingBlockID: [NSRange]] {
        var ranges: [ReadingBlockID: [NSRange]] = [:]
        for item in model.displayItems() {
            let local = annotationRanges(forBlock: item.block)
            if !local.isEmpty {
                ranges[item.block.id] = local
            }
        }
        return ranges
    }

    /// Validated block-local ranges for one block: the paragraph's current
    /// text is checked against each mark's saved quote before rendering.
    private func annotationRanges(forBlock block: ReadingBlock) -> [NSRange] {
        guard let paragraph = model.paragraphs.first(where: { $0.id == block.paragraphID }) else { return [] }
        return annotationsStore.localRanges(
            forParagraph: block.paragraphID,
            block: block,
            paragraphText: paragraph.text
        )
    }

    /// A section jump or citation can move the reading anchor inside the
    /// resident window: the composed pages stay identical, so the page
    /// signature keeps them and the pager has to follow the anchor itself.
    private func realignPagesWithAnchor() {
        guard displayMode == .page, !pages.isEmpty,
              let target = targetPageIndex(),
              target != visiblePageIndex else { return }
        pager.setPage(target, animated: false)
        visiblePageIndex = target
        updateSpeechHighlights()
    }

    /// The footer after the text: import state, recoverable imports, and the
    /// bounded on-device OCR entry for scanned PDF pages.
    private func renderFooter() {
        guard let document = model.document else {
            footerView.isHidden = true
            return
        }
        footerView.isHidden = false
        footerView.onRecognizePages = { [weak self] in self?.showScannedPages() }
        footerView.configure(
            document: document,
            format: model.format,
            residentWindowEmpty: model.paragraphs.isEmpty,
            missingPages: model.missingPages,
            sourceURL: model.sourceURL,
            isActiveImport: AppServices.importer?.job?.documentID == document.id,
            importer: AppServices.importer,
            context: AppServices.context
        )
        fitFooterToContent()
    }

    /// `tableFooterView` never self-sizes; fit the footer to its autolayout
    /// height at the current table width so the import progress, recoverable
    /// imports, and the OCR entry are actually on screen instead of clipped
    /// inside a zero-height footer.
    private func fitFooterToContent() {
        guard !footerView.isHidden, tableView.bounds.width > 1 else { return }
        let size = footerView.systemLayoutSizeFitting(
            CGSize(width: tableView.bounds.width, height: 0),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
        let current = footerView.frame.size
        guard abs(current.height - size.height) > 0.5
                || abs(current.width - tableView.bounds.width) > 0.5 else { return }
        footerView.frame = CGRect(origin: .zero, size: CGSize(width: tableView.bounds.width, height: size.height))
        tableView.tableFooterView = footerView
    }

    private func reloadVisibleBlocks() {
        guard displayMode == .scroll, view.window != nil else {
            renderContent(animated: false)
            return
        }
        isApplyingReload = true
        tableView.reloadData()
        isApplyingReload = false
    }

    private func scrollToRequestedBlock() {
        let items = displayItems()
        guard !isApplyingReload, !tableView.isHidden,
              let request = model.blockScrollRequest,
              request != lastHandledScrollRequest,
              tableView.window != nil, tableView.bounds.height > 0,
              lastScrollSignature == scrollSignature(for: items),
              let index = items.firstIndex(where: { $0.id == request.blockID }),
              index < tableView.numberOfRows(inSection: 0) else { return }
        isApplyingReload = true
        defer { isApplyingReload = false }
        view.layoutIfNeeded()
        fitFooterToContent()
        tableView.layoutIfNeeded()
        guard model.blockScrollRequest == request,
              lastScrollSignature == scrollSignature(for: displayItems()) else { return }
        let path = IndexPath(row: index, section: 0)
        tableView.scrollToRow(at: path, at: .top, animated: false)
        tableView.layoutIfNeeded()

        // The first scroll can use estimated heights. Align again once the
        // target row has been measured in the visible table.
        guard model.blockScrollRequest == request,
              let cell = tableView.cellForRow(at: path) as? ReaderBlockCell,
              let block = cell.content.block, block.id == request.blockID else { return }
        tableView.scrollToRow(at: path, at: .top, animated: false)
        tableView.layoutIfNeeded()
        defer {
            lastReportedTopBlock = request.blockID
            lastScrollViewportHeight = tableView.bounds.height
            lastHandledScrollRequest = request
            if isChangingReadingMode {
                let saved = model.document?.lastParagraphID
                Self.positionLog.debug("Restored Scroll with stored paragraph \(String(describing: saved), privacy: .private)")
            }
        }
        guard let pageAnchor, pageAnchor.firstBlockID == request.blockID,
              let text = cell.content.readingTextView else { return }
        cell.layoutIfNeeded()
        let blockStart = block.startUTF16
        let offset = pageAnchor.firstTextOffset - blockStart
        guard offset > 0, let position = text.position(from: text.beginningOfDocument, offset: offset) else { return }
        let target = text.convert(text.caretRect(for: position), to: tableView).minY
        guard target.isFinite else { return }
        let inset = tableView.adjustedContentInset
        let bottom = tableView.contentSize.height + inset.bottom - tableView.bounds.height
        tableView.setContentOffset(
            CGPoint(x: tableView.contentOffset.x, y: max(-inset.top, min(target - inset.top, bottom))), animated: false
        )
    }

    private func displayItems() -> [ReaderDisplayItem] {
        model.displayItems()
    }

    private func scrollSignature(for items: [ReaderDisplayItem]) -> ScrollSignature {
        ScrollSignature(first: items.first?.id, last: items.last?.id, count: items.count, version: model.tailVersion)
    }

    // MARK: - Toolbar

    private func readerChromeColor(_ color: UIColor) -> UIColor {
        guard readerSettings.interfaceStyle != .unspecified else { return color }
        let traits = UITraitCollection(traitsFrom: [
            traitCollection, UITraitCollection(userInterfaceStyle: readerSettings.interfaceStyle),
        ])
        return color.resolvedColor(with: traits)
    }

    private func updateNavigationAppearance() {
        let foreground = readerChromeColor(.label)
        let appearance = MargenTheme.Interface.navigationAppearance(
            background: readerSettings.backgroundOverride ?? readerChromeColor(.systemBackground),
            foreground: foreground,
            divider: readerChromeColor(.separator).withAlphaComponent(0.24)
        )
        appearance.titleTextAttributes = [
            .font: MargenTheme.TabContent.font(.subheadline, weight: .semibold, compatibleWith: traitCollection),
            .foregroundColor: foreground,
        ]
        navigationItem.standardAppearance = appearance
        navigationItem.scrollEdgeAppearance = appearance
        navigationItem.compactAppearance = appearance
    }

    private func renderToolbar() {
        // The native navigation label sizes alongside Back and the toolbar
        // actions without relying on a custom view installed before loading.
        if navigationItem.title != model.document?.title {
            navigationItem.title = model.document?.title
        }
        lastToolbarSectionCount = model.sections.count
        lastToolbarHasPosition = model.currentBlockID != nil
        let modeSymbol = displayMode == .scroll ? "rectangle.split.2x1" : "text.justify.leading"
        modeItem.image = UIImage(systemName: modeSymbol)
        modeItem.accessibilityLabel = displayMode == .scroll
            ? "Cambiar a lectura paginada" : "Cambiar a lectura con scroll"
        contentsItem.image = UIImage(systemName: "list.bullet")
        contentsItem.accessibilityLabel = "Índice"
        contentsItem.isEnabled = !model.sections.isEmpty

        let bookmarkTitled = currentLocationBookmarked
        let bookmarkAction = UIAction(
            title: bookmarkTitled ? "Quitar marcador" : "Agregar marcador",
            image: UIImage(systemName: bookmarkTitled ? "bookmark.slash" : "bookmark"),
            attributes: model.currentParagraphID == nil ? [.disabled] : []
        ) { [weak self] _ in self?.toggleBookmark() }

        let searchAction = UIAction(
            title: "Buscar en el libro",
            image: UIImage(systemName: "magnifyingglass")
        ) { [weak self] _ in self?.showSearch() }

        let audioAction = UIAction(
            title: "Audio del libro",
            image: UIImage(systemName: "waveform.circle")
        ) { [weak self] _ in self?.showBookAudio() }

        let settingsAction = UIAction(
            title: "Temas y ajustes",
            image: UIImage(systemName: "textformat")
        ) { [weak self] _ in self?.showSettings() }
        var navigationActions: [UIMenuElement] = [bookmarkAction, searchAction]
        if annotationReturnAnchor != nil {
            navigationActions.append(UIAction(title: "Volver a la lectura anterior", image: UIImage(systemName: "arrow.uturn.backward")) { [weak self] _ in
                self?.returnFromAnnotation()
            })
        }
        if model.format == .pdf {
            navigationActions.append(UIAction(
                title: "Ver página del PDF", image: UIImage(systemName: "doc.text.magnifyingglass"),
                attributes: model.sourceURL == nil ? [.disabled] : []
            ) { [weak self] _ in self?.showPDFPage() })
        }
        let hasPosition = model.currentBlockID != nil
        let narrateAction = UIAction(
            title: "Escuchar desde aquí", image: UIImage(systemName: "headphones"),
            attributes: hasPosition ? [] : [.disabled]
        ) { [weak self] _ in self?.startNarration() }
        let followAction = UIAction(
            title: "Seguir la narración en pantalla", image: UIImage(systemName: "eye"),
            state: followsNarration ? .on : .off
        ) { [weak self] _ in
            self?.toggleNarrationFollowing()
        }
        let selectAction = UIAction(
            title: "Seleccionar párrafo actual", image: UIImage(systemName: "text.alignleft"),
            attributes: hasPosition ? [] : [.disabled]
        ) { [weak self] _ in
            guard let self, let id = self.model.currentBlockID,
                  let item = self.displayItems().first(where: { $0.id == id }), item.kind != .image else { return }
            self.selectParagraph(containing: item.block)
        }
        var readingActions: [UIMenuElement] = [narrateAction, followAction, selectAction, settingsAction, audioAction]
        if showsRepasoShortcut {
            readingActions.append(UIAction(
                title: "Repaso", image: UIImage(systemName: "checkmark.circle"),
                attributes: model.currentParagraphID == nil ? [.disabled] : []
            ) { [weak self] _ in self?.showRepaso() })
        }

        let reminderMenu = UIMenu(
            title: "Recordatorio",
            children: [
                UIAction(title: "En 24 horas", image: UIImage(systemName: "bell.badge"), attributes: isSchedulingReminder ? [.disabled] : []) { [weak self] _ in
                    self?.scheduleReminder()
                },
                UIAction(title: "Quitar recordatorio", image: UIImage(systemName: "bell.slash")) { [weak self] _ in
                    guard let self, let document = self.model.document else { return }
                    ReadingReminder.cancel(for: document.id)
                    self.notice = "Recordatorio eliminado."
                    self.presentNotice()
                },
            ]
        )
        let groups: [UIMenuElement] = [
            UIMenu(title: "En el libro", options: .displayInline, children: navigationActions),
            UIMenu(title: "Herramientas de lectura", options: .displayInline, children: readingActions),
            reminderMenu,
        ]

        optionsItem.image = UIImage(systemName: "ellipsis.circle")
        optionsItem.menu = UIMenu(children: groups)
        optionsItem.accessibilityLabel = "Más opciones"
        optionsItem.accessibilityHint = hasPosition
            ? "Incluye Escuchar desde aquí y las herramientas del libro." : nil
        let navigationItems: [UIBarButtonItem] = [modeItem, contentsItem, optionsItem]
        for item in navigationItems {
            item.tintColor = readerChromeColor(.label)
        }
    }

    // MARK: - Blocks

    private func blockItem(at indexPath: IndexPath) -> ReaderDisplayItem? {
        let items = displayItems()
        guard indexPath.row < items.count else { return nil }
        return items[indexPath.row]
    }

    /// An explicit selection only changes the action bar, never the saved location.
    private func selectBlock(_ block: ReadingBlock) {
        let isSelected = selectedBlockID == block.id
        selectedBlockID = isSelected ? nil : block.id
        if !isSelected {
            hideSelectionBar()
        }
        reloadVisibleBlocks()
        bottomBar.configure(state: bottomBarState())
        updatePageSelectedActions()
        lineGuide.refresh()
    }

    @objc private func backgroundTapped(_ gesture: UITapGestureRecognizer) {
        // The text view owns text selection. Tapping outside clears it.
        guard let hitView = gesture.view?.hitTest(gesture.location(in: gesture.view), with: nil),
              hitView.selfOrAncestor(ofType: ReaderBlockContentView.self) == nil
        else { return }
        selectedBlockID = nil
        hideSelectionBar()
        reloadVisibleBlocks()
        bottomBar.configure(state: bottomBarState())
        updatePageSelectedActions()
    }

    private func speechState() -> (label: String, symbol: String)? {
        guard speech.activeBlockID != nil else { return nil }
        if speech.isFinished {
            return ("Terminado. Puedes repetirlo.", "checkmark.circle")
        }
        if speech.isLoading {
            return ("Preparando audio", "hourglass")
        }
        return speech.isPlaying
            ? ("En reproducción", "speaker.wave.2.fill")
            : ("En pausa", "speaker.pause")
    }

    private var speechHighlightRange: NSRange? {
        speech.wordRange ?? (speech.mode == .cloud && speech.isPlaying ? speech.passageRange : nil)
    }

    private var speechMark: ReaderSpeechMark? {
        guard let blockID = speech.activeBlockID, let range = speechHighlightRange else { return nil }
        return ReaderSpeechMark(blockID: blockID, range: range, wholeParagraph: lastSpeechRequest?.wholeParagraph == true)
    }

    /// Word-highlight updates touch only the block being spoken, so the rest
    /// of the page never re-lays out during playback.
    private func updateSpeechHighlights() {
        let mark = speechMark
        let state = mark != nil ? speechState() : nil

        for case let cell as ReaderBlockCell in tableView.visibleCells {
            guard let block = cell.content.block else { continue }
            if let range = mark?.range(in: block) {
                cell.content.updateSpeech(wordRange: range, speechState: state, showsInlineStatus: false)
            } else if cell.content.isShowingSpeech {
                cell.content.updateSpeech(wordRange: nil, speechState: nil)
            }
        }
        if displayMode == .page {
            pager.updateSpeech(mark: mark, state: state)
        }
    }

    // MARK: - Scroll mode

    // MARK: - Page mode

    /// The page that holds the current block, so a mode switch or a window
    /// load lands exactly where the reader was.
    private func targetPageIndex() -> Int? {
        guard let current = model.currentBlockID else { return pages.firstIndex(where: { !$0.items.isEmpty }) }
        if let pageAnchor, pageAnchor.firstBlockID == current,
           let matchingPage = pages.firstIndex(where: { page in
               page.items.contains { $0.id == current && $0.containsSourceOffset(pageAnchor.firstTextOffset) }
           }) {
            return matchingPage
        }
        return pages.firstIndex { page in
            page.items.contains { $0.id == current }
        } ?? pages.firstIndex(where: { !$0.items.isEmpty })
    }

    private func handlePageChange(_ change: PagedReaderView.PageChange) {
        let index = change.index
        guard displayMode == .page, pages.indices.contains(index),
              pages[index].id == change.anchor else { return }
        let previous = model.document?.lastParagraphID
        visiblePageIndex = index
        pageAnchor = change.anchor
        selectedBlockID = nil
        hideSelectionBar()
        model.didScroll(to: change.anchor.firstBlockID)
        let stored = model.document?.lastParagraphID
        Self.positionLog.debug("Page confirmed by \(change.source.rawValue, privacy: .public), index \(index), offset \(change.anchor.firstTextOffset), stored before \(String(describing: previous), privacy: .private), after \(String(describing: stored), privacy: .private)")
        view.setNeedsLayout()
        if index >= pages.count - 1 {
            model.loadMoreAfter()
        }
        if index == 0 {
            model.loadMoreBefore()
        }
        bottomBar.configure(state: bottomBarState())
        updateSpeechHighlights()
        lineGuide.refresh()
    }

    /// Apple Books-style tap zones: tapping near an edge flips the page,
    /// tapping the middle clears any selection.
    func flipPage(at point: CGPoint, in size: CGSize) {
        let width = max(size.width, 1)
        if point.x < width * 0.28 {
            flipPage(by: -1)
        } else if point.x > width * 0.72 {
            flipPage(by: 1)
        } else {
            selectedBlockID = nil
            hideSelectionBar()
            updatePageSelectedActions()
            bottomBar.configure(state: bottomBarState())
        }
    }

    private func flipPage(by offset: Int) {
        guard displayMode == .page, !pager.hasPageTurnInProgress else { return }
        view.layoutIfNeeded()
        recomposePagesIfChanged()
        let next = visiblePageIndex + offset
        if pages.indices.contains(next) {
            pager.setPage(next)
        } else if offset > 0 {
            model.loadMoreAfter()
        } else {
            model.loadMoreBefore()
        }
    }

    /// The selected block's actions in the bottom bar: the same predictable
    /// location in scroll and paged modes.
    private func pageSelectedActions() -> SelectedBlockActions? {
        guard let id = selectedBlockID,
              let paragraph = model.paragraphs.first(where: { $0.id == id.paragraphID }),
              let block = model.displayBlocks(for: paragraph).first(where: { $0.id == id }) else {
            return nil
        }
        return SelectedBlockActions(
            title: block.text,
            preferredVoice: preferredSpeechVoice,
            onListenDevice: { [weak self] in
                self?.playBlockOnDevice(block: block)
            },
            onListenCloud: { [weak self] in
                self?.requestCloudSpeech(block: block)
            },
            onUnderstand: { [weak self] in
                self?.openHelp(block: block)
            }
        )
    }

    private func updatePageSelectedActions() {
        bottomBar.setSelectedActions(speech.activeBlockID == nil && !speech.isLoading && !isFindingNarration
            ? pageSelectedActions() : nil)
    }

    // MARK: - Modes

    var isChangingReadingMode: Bool { modeTransition != nil }
    var isRestoringScrollPosition: Bool {
        displayMode == .scroll && model.blockScrollRequest != lastHandledScrollRequest
    }

    var positionDiagnostic: String {
        "mode=\(displayMode.rawValue) transitioning=\(isChangingReadingMode) restoring=\(isRestoringScrollPosition) index=\(visiblePageIndex) "
            + "anchor=\(String(describing: pageAnchor)) block=\(String(describing: model.currentBlockID)) "
            + "saved=\(String(describing: model.document?.lastParagraphID)) "
            + "compositionHeight=\(String(describing: lastPageSignature?.height)) \(pager.positionDiagnostic)"
    }

    @IBAction private func switchDisplayMode() {
        selectedBlockID = nil
        hideSelectionBar()
        lastReportedTopBlock = nil
        let trace = OSSignpostID(log: Self.timing)
        os_signpost(.begin, log: Self.timing, name: "Reading mode transition", signpostID: trace)
        let next: DisplayMode = displayMode == .scroll ? .page : .scroll
        let transition = UUID()
        modeTransition = transition
        if next == .scroll {
            model.revealCurrentBlock()
        }
        UserDefaults.standard.set(next.rawValue, forKey: Self.displayModeKey)
        renderToolbar()
        UIView.transition(
            with: containerView,
            duration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.2,
            options: [.transitionCrossDissolve, .curveEaseInOut]
        ) {
            // Apply the bar's new height before restoring a table position or
            // composing a page for the new viewport.
            self.bottomBar.configure(state: self.bottomBarState())
            if next == .page {
                self.view.setNeedsLayout()
                self.view.layoutIfNeeded()
            }
            self.renderContent(animated: true)
            if next == .scroll {
                // Discard an unfinished turn and leave the hidden pager on
                // the last page that committed a reading position.
                self.pager.setPage(self.visiblePageIndex, animated: false)
            }
            self.view.layoutIfNeeded()
            if next == .page {
                self.bottomBar.configure(state: self.bottomBarState())
                self.view.layoutIfNeeded()
            }
        } completion: { _ in
            os_signpost(.end, log: Self.timing, name: "Reading mode transition", signpostID: trace)
            if self.modeTransition == transition { self.modeTransition = nil }
        }
    }

    // MARK: - Actions and sheets

    @IBAction private func showTOC() {
        let bookmarks = (annotationsStore.bookmarksByDocument[documentID] ?? []).map { bookmark in
            ReaderContentsViewController.BookmarkRow(
                paragraphID: bookmark.paragraphID,
                blockIndex: Int(bookmark.blockIndex),
                title: bookmark.label ?? bookmark.sectionTitle ?? "Marcador",
                detail: bookmark.sectionTitle ?? "Sección \(bookmark.sectionIndex + 1)"
            )
        }
        let contents = ReaderContentsViewController.fromStoryboard(
            sections: model.sections,
            currentIndex: model.currentSectionIndex,
            bookmarks: bookmarks,
            annotations: annotationRows()
        )
        contents.onSelect = { [weak self] section in
            self?.pageAnchor = nil
            self?.model.jump(to: section)
            self?.presentedViewController?.dismiss(animated: true)
        }
        contents.onSelectBookmark = { [weak self] row in
            self?.presentedViewController?.dismiss(animated: true) {
                // Reopen at the exact saved block, not just the paragraph:
                // the bookmark keeps the fragment of a long paragraph where
                // it was placed.
                self?.pageAnchor = nil
                self?.model.jump(to: row.paragraphID, blockIndex: row.blockIndex)
            }
        }
        contents.onSelectAnnotation = { [weak self, weak contents] row in
            guard let self, let contents else { return }
            if let note = row.annotation.noteText {
                self.showSavedNote(note, annotation: row.annotation, from: contents)
            } else {
                self.jumpToAnnotation(row.annotation, from: contents)
            }
        }
        contents.onDeleteAnnotation = { [weak self, weak contents] row in
            guard let self, let contents else { return false }
            return self.removeAnnotation(row.annotation, from: contents, contents: contents)
        }
        let navigation = UINavigationController(rootViewController: contents)
        navigation.navigationBar.tintColor = MargenTheme.Companion.text
        contents.navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Cerrar", primaryAction: UIAction { [weak navigation] _ in
            navigation?.dismiss(animated: true)
        })
        present(navigation, animated: true)
    }

    private func annotationRows() -> [ReaderContentsViewController.AnnotationRow] {
        annotationsStore.annotationsByParagraph.values.flatMap { $0 }
            .sorted { $0.createdAt < $1.createdAt }
            .map { annotation in
                ReaderContentsViewController.AnnotationRow(
                    annotation: annotation,
                    title: annotation.quotedText,
                    detail: annotation.noteText ?? "Sección \(annotation.sectionIndex + 1)"
                )
            }
    }

    private func showSavedNote(_ text: String, annotation: ReaderAnnotation, from contents: ReaderContentsViewController) {
        let detail = ReaderNoteDetailViewController.fromStoryboard(
            note: text, quote: annotation.quotedText, canLocateQuote: canLocate(annotation)
        )
        detail.onJump = { [weak self, weak detail] in
            guard let detail else { return }
            self?.jumpToAnnotation(annotation, from: detail)
        }
        detail.onEdit = { [weak self, weak detail, weak contents] in
            guard let self, let detail, let contents else { return }
            self.presentNoteEditor(note: annotation.noteText ?? "", from: detail) { [weak self, weak detail, weak contents] note in
                guard let self, let detail, let contents else { return }
                do {
                    try self.annotationsStore.updateNote(annotation, note: note)
                    detail.setNote(note)
                    contents.updateAnnotations(self.annotationRows())
                    self.announceLocalChange("Nota guardada.")
                } catch {
                    self.presentAnnotationError("No se pudo guardar la nota.", from: detail)
                }
            }
        }
        detail.onDelete = { [weak self, weak detail, weak contents] in
            guard let self, let detail, let contents else { return }
            if self.removeAnnotation(annotation, from: detail, contents: contents) {
                detail.navigationController?.popViewController(animated: !UIAccessibility.isReduceMotionEnabled)
            }
        }
        contents.navigationController?.pushViewController(detail, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    private func canLocate(_ annotation: ReaderAnnotation) -> Bool {
        guard let context = AppServices.context, let document = model.document else { return false }
        let request = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
        request.predicate = NSPredicate(format: "id == %@ AND document == %@", annotation.paragraphID as CVarArg, document)
        request.fetchLimit = 1
        guard let paragraph = (try? context.fetch(request))?.first else { return false }
        return !annotationsStore.isStale(annotation, paragraphText: paragraph.text)
    }

    private func jumpToAnnotation(_ annotation: ReaderAnnotation, from controller: UIViewController) {
        guard canLocate(annotation) else {
            presentAnnotationError("El fragmento guardado ya no coincide con el texto.", from: controller)
            return
        }
        let paragraphID = annotation.paragraphID
        let offset = annotation.paragraphRange.location
        controller.navigationController?.dismiss(animated: true) { [weak self] in
            guard let self else { return }
            if let previous = self.model.currentBlockID {
                self.annotationReturnAnchor = (previous, self.pageAnchor)
            }
            self.model.jump(to: paragraphID, utf16Offset: offset)
            if let id = self.model.currentBlockID {
                self.pageAnchor = ReaderPageID(firstBlockID: id, firstTextOffset: offset)
            }
            self.renderToolbar()
        }
    }

    private func returnFromAnnotation() {
        guard let anchor = annotationReturnAnchor else { return }
        annotationReturnAnchor = nil
        pageAnchor = anchor.page
        model.jump(to: anchor.block.paragraphID, blockIndex: anchor.block.index)
        renderToolbar()
    }

    private func removeAnnotation(
        _ annotation: ReaderAnnotation, from controller: UIViewController, contents: ReaderContentsViewController
    ) -> Bool {
        do {
            try annotationsStore.remove(annotation)
            contents.updateAnnotations(annotationRows())
            refreshAfterAnnotationChange()
            announceLocalChange("Anotación eliminada.")
            return true
        } catch {
            presentAnnotationError("No se pudo eliminar la anotación.", from: controller)
            return false
        }
    }

    private func presentAnnotationError(_ text: String, from controller: UIViewController) {
        let alert = UIAlertController(title: text, message: nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Aceptar", style: .default))
        controller.present(alert, animated: true)
    }

    private func announceLocalChange(_ message: String) {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        UIAccessibility.post(notification: .announcement, argument: message)
    }

    /// True when the exact block the reader is on already has a bookmark.
    private var currentLocationBookmarked: Bool {
        guard let paragraphID = model.currentParagraphID,
              let blockIndex = model.currentBlockID?.index
        else { return false }
        return annotationsStore.isBookmarked(paragraphID: paragraphID, blockIndex: blockIndex)
    }

    private func toggleBookmark() {
        guard let document = model.document,
              let paragraphID = model.currentParagraphID,
              let blockIndex = model.currentBlockID?.index,
              let paragraph = model.paragraphs.first(where: { $0.id == paragraphID })
        else { return }
        if currentLocationBookmarked {
            if annotationsStore.removeBookmark(document: document, paragraphID: paragraphID, blockIndex: blockIndex) {
                announceLocalChange("Marcador quitado.")
            } else {
                notice = "No se pudo quitar el marcador."
            }
        } else {
            do {
                _ = try annotationsStore.addBookmark(
                    document: document,
                    sectionIndex: Int(paragraph.sectionIndex),
                    sectionTitle: paragraph.sectionTitle,
                    paragraphID: paragraphID,
                    blockIndex: blockIndex,
                    label: nil
                )
                announceLocalChange("Marcador guardado. Lo encuentras en Contenidos.")
            } catch {
                notice = "No se pudo guardar el marcador. \(error.localizedDescription)"
            }
        }
        presentNotice()
        renderToolbar()
    }

    private func showSearch(initialQuery: String? = nil) {
        guard let context = AppServices.context else { return }
        let search = BookSearchViewController.fromStoryboard(documentID: documentID, context: context, initialQuery: initialQuery)
        search.onJump = { [weak self] paragraphID, _ in
            guard let self else { return }
            self.presentedViewController?.dismiss(animated: true) {
                self.pageAnchor = nil
                self.model.jump(to: paragraphID)
            }
        }
        let navigation = UINavigationController(rootViewController: search)
        navigation.modalPresentationStyle = .pageSheet
        present(navigation, animated: true)
    }

    private func showSettings() {
        let settings = ReaderSettingsViewController.instantiate(settings: readerSettings)
        settings.onChange = { [weak self] _ in
            self?.applyReaderSettings(animated: false)
        }
        let navigation = UINavigationController(rootViewController: settings)
        navigation.modalPresentationStyle = .pageSheet
        navigation.overrideUserInterfaceStyle = readerSettings.interfaceStyle
        if let sheet = navigation.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
            sheet.preferredCornerRadius = 26
            sheet.prefersScrollingExpandsWhenScrolledToEdge = true
        }
        present(navigation, animated: true)
    }

    private func showBookAudio() {
        guard let context = AppServices.context,
              let preparation = AppServices.audioPreparation else { return }
        let sheet = BookAudioSheetViewController.instantiate(
            documentID: documentID, context: context, client: client, preparation: preparation
        )
        let navigation = UINavigationController(rootViewController: sheet)
        navigation.modalPresentationStyle = .pageSheet
        if let sheetPresentation = navigation.sheetPresentationController {
            sheetPresentation.detents = [.medium(), .large()]
            sheetPresentation.prefersGrabberVisible = true
        }
        present(navigation, animated: true)
    }

    @objc private func showRepaso() {
        guard let document = model.document, let context = AppServices.context else { return }
        let repaso = RepasoViewController.instantiate(
            context: context,
            documentID: document.id,
            client: client,
            currentParagraphID: model.currentParagraphID,
            initialSessionID: nil,
            showsCloseButton: true,
            analytics: analytics,
            onOpenCitation: { [weak self] paragraphID in
                guard let self else { return }
                guard let navigation = self.presentedViewController as? UINavigationController else { return }
                let reader = ReaderViewController.instantiate(
                    documentID: document.id,
                    initialParagraphID: paragraphID,
                    client: self.client,
                    showsRepasoShortcut: false,
                    // The owning reader's interval is still open behind this
                    // sheet, so a second interval here would double count the
                    // same foreground reading time.
                    analytics: nil
                )
                reader.hidesBottomBarWhenPushed = true
                navigation.pushViewController(reader, animated: true)
            }
        )
        let navigation = UINavigationController(rootViewController: repaso)
        present(navigation, animated: true)
    }

    private func showPDFPage() {
        guard let url = model.sourceURL else { return }
        let controller = PDFPageImageViewController.fromStoryboard(url: url, pageIndex: model.currentSectionIndex ?? 0)
        present(UINavigationController(rootViewController: controller), animated: true)
    }

    private func showScannedPages() {
        guard let url = model.sourceURL, let context = AppServices.context else { return }
        let controller = ScannedPagesViewController.instantiate(
            documentID: documentID,
            pdfURL: url,
            pages: ScannedPageOCR.nextGroup(from: model.missingPages),
            context: context
        )
        let navigation = UINavigationController(rootViewController: controller)
        navigation.modalPresentationStyle = .pageSheet
        if let sheet = navigation.sheetPresentationController {
            sheet.detents = [.large()]
        }
        present(navigation, animated: true)
    }

    private func beginAudioTiming() {
        endAudioTiming()
        let trace = OSSignpostID(log: Self.timing)
        audioStart = trace
        os_signpost(.begin, log: Self.timing, name: "Audio command to playback state", signpostID: trace)
    }

    private func endAudioTiming() {
        guard let trace = audioStart else { return }
        audioStart = nil
        os_signpost(.end, log: Self.timing, name: "Audio command to playback state", signpostID: trace)
    }

    private var followsNarration: Bool {
        UserDefaults.standard.bool(forKey: Self.followsNarrationKey)
    }

    func toggleNarrationFollowing() {
        setNarrationFollowing(!followsNarration)
    }

    private func setNarrationFollowing(_ follows: Bool) {
        UserDefaults.standard.set(follows, forKey: Self.followsNarrationKey)
        renderToolbar()
    }

    private func stopSpeech() {
        speechTask?.cancel()
        speechTask = nil
        narrationStartBlockID = nil
        narrationOrigin = nil
        isFindingNarration = false
        wantsListeningGesture = false
        bottomBar.stopListeningGesture()
        folio?.stopListeningGesture()
        endAudioTiming()
        speech.stop()
    }

    func startNarration() {
        startNarration(from: nil, atOffset: nil)
    }

    private func startNarration(from anchor: ReadingBlockID?, atOffset startingOffset: Int?) {
        guard let id = anchor ?? model.currentBlockID else { return }
        let firstSlice = displayMode == .page && pages.indices.contains(visiblePageIndex)
            ? pages[visiblePageIndex].items.first : nil
        let visibleOffset = firstSlice?.id == id
            ? (firstSlice.map { $0.renderedBlock.startUTF16 - $0.block.startUTF16 } ?? 0) : 0
        let offset = startingOffset ?? visibleOffset
        stopSpeech()
        speech.errorMessage = nil
        lastSpeechRequest = nil
        narrationStartBlockID = id
        narrationOrigin = (id, offset)
        isFindingNarration = true
        wantsListeningGesture = true
        beginAudioTiming()
        renderSpeech()
        speechTask = Task { [weak self] in
            guard let self else { return }
            do {
                let first = try await self.model.firstNarratableBlock(atOrAfter: id)
                try Task.checkCancellation()
                self.speechTask = nil
                self.isFindingNarration = false
                guard let first else {
                    self.speech.errorMessage = "No queda texto para escuchar."
                    return
                }
                self.speech.playContinuouslyOnDevice(
                    from: first,
                    startOffset: first.id == id ? offset : 0,
                    next: { [weak self] currentID in
                        try await self?.model.nextNarratableBlock(after: currentID)
                    },
                    onBlockStarted: { [weak self] playingID in
                        guard let self else { return }
                        self.narrationStartBlockID = playingID
                        if self.followsNarration, self.model.currentBlockID != playingID {
                            self.moveReadingToNarration(playingID)
                        }
                    }
                )
            } catch is CancellationError {
                return
            } catch {
                self.speechTask = nil
                self.isFindingNarration = false
                self.speech.errorMessage = "No se pudo preparar el texto para escuchar."
            }
        }
    }

    private func moveReadingToNarration(_ id: ReadingBlockID) {
        pageAnchor = nil
        model.jump(to: id.paragraphID, blockIndex: id.index)
    }

    private func playBlockOnDevice(
        block: ReadingBlock, text: String? = nil, highlightOffset: Int = 0, wholeParagraph: Bool = false
    ) {
        stopSpeech()
        wantsListeningGesture = true
        os_signpost(.event, log: Self.timing, name: "On-device voice selected")
        beginAudioTiming()
        let passage = text ?? block.text
        lastSpeechRequest = SpeechRequest(
            block: block, text: passage, highlightOffset: highlightOffset, cloud: false, wholeParagraph: wholeParagraph
        )
        preferredSpeechVoice = "device"
        hideSelectionBar()
        speech.playOnDevice(id: block.id, text: passage, highlightOffset: highlightOffset)
    }

    private func requestCloudSpeech(
        block: ReadingBlock, text: String? = nil, highlightOffset: Int = 0, wholeParagraph: Bool = false
    ) {
        stopSpeech()
        speech.errorMessage = nil
        let request = SpeechRequest(
            block: block, text: text ?? block.text, highlightOffset: highlightOffset, cloud: true, wholeParagraph: wholeParagraph
        )
        lastSpeechRequest = request
        preferredSpeechVoice = "cloud"
        hideSelectionBar()
        speechTask = Task { [weak self] in
            guard let self else { return }
            let trace = OSSignpostID(log: Self.timing)
            os_signpost(.begin, log: Self.timing, name: "Audio cache preflight", signpostID: trace)
            let cached = await self.speech.hasCachedDeepgramAudio(for: request.text)
            os_signpost(.end, log: Self.timing, name: "Audio cache preflight", signpostID: trace)
            guard !Task.isCancelled else { return }
            self.speechTask = nil
            if cached {
                os_signpost(.event, log: Self.timing, name: "Cached cloud voice selected")
                self.playCloudSpeech(request, permitNetwork: false)
            } else {
                self.presentCloudConsent(for: request)
            }
        }
    }

    private func playCloudSpeech(_ request: SpeechRequest, permitNetwork: Bool) {
        wantsListeningGesture = true
        beginAudioTiming()
        speech.playDeepgram(
            id: request.block.id, text: request.text, client: client,
            permitNetwork: permitNetwork, highlightOffset: request.highlightOffset
        )
    }

    private func presentCloudConsent(for request: SpeechRequest) {
        let alert = UIAlertController(
            title: "Escuchar con Deepgram",
            message: "Se enviará solo este fragmento a Deepgram para generar el audio.",
            preferredStyle: .actionSheet
        )
        alert.addAction(UIAlertAction(title: "Enviar y escuchar", style: .default) { [weak self] _ in
            guard let self else { return }
            os_signpost(.event, log: Self.timing, name: "Cloud voice consent granted")
            self.playCloudSpeech(request, permitNetwork: true)
        })
        alert.addAction(UIAlertAction(title: "Cancelar", style: .cancel))
        if let popover = alert.popoverPresentationController {
            let source: UIView = bottomBar.isHidden ? view : bottomBar
            popover.sourceView = source
            popover.sourceRect = source.bounds
        }
        guard view.window != nil, presentedViewController == nil else { return }
        present(alert, animated: true)
    }

    private func openHelp(block: ReadingBlock, passage: String? = nil) {
        helpReturnBlockID = block.id
        let help = ParagraphHelpViewController.instantiate(
            paragraph: passage ?? block.text,
            client: client,
            results: nil,
            analytics: analytics
        )
        help.modalPresentationStyle = .pageSheet
        if let sheet = help.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            if traitCollection.preferredContentSizeCategory.isAccessibilityCategory {
                sheet.selectedDetentIdentifier = .large
            }
            sheet.prefersGrabberVisible = true
            sheet.prefersScrollingExpandsWhenScrolledToEdge = true
        }
        help.onDisappearCallback = { [weak self] in self?.restoreHelpFocus() }
        present(help, animated: true)
    }

    // MARK: - Selection actions

    /// Shows the precise-selection bar for one block. The range arrives in
    /// block-local space (the text view only knows its own ≤320-character
    /// piece), so it is translated to the parent paragraph's space before it
    /// is read, saved, searched, or shared. Copy and Share take exactly the
    /// selected characters through the system pasteboard and share sheet;
    /// translation stays in the system selection menu (no new service, no
    /// new consent).
    private func showSelectionActions(for block: ReadingBlock, blockRange: NSRange) {
        guard let paragraph = model.paragraphs.first(where: { $0.id == block.paragraphID }),
              let paragraphRange = block.paragraphRange(forBlockRange: blockRange),
              let logicalBlock = model.displayBlocks(for: paragraph).first(where: { $0.id == block.id })
        else { return }
        showSelectionActions(for: paragraph, block: logicalBlock, paragraphRange: paragraphRange, wholeParagraph: false)
    }

    private func selectParagraph(containing block: ReadingBlock) {
        guard let paragraph = model.paragraphs.first(where: { $0.id == block.paragraphID }),
              let first = model.displayBlocks(for: paragraph).first else { return }
        selectedBlockID = nil
        clearNativeSelection(in: containerView)
        updatePageSelectedActions()
        showSelectionActions(
            for: paragraph, block: first,
            paragraphRange: NSRange(location: 0, length: paragraph.text.utf16.count), wholeParagraph: true
        )
    }

    private func showSelectionActions(
        for paragraph: ReadingParagraph, block: ReadingBlock, paragraphRange: NSRange, wholeParagraph: Bool
    ) {
        let selectedText = Self.text(in: paragraph.text, range: paragraphRange)
        guard !selectedText.isEmpty else { return }
        let alreadyHighlighted = annotationsStore.hasAnnotation(
            inParagraph: block.paragraphID,
            overlapping: paragraphRange
        )

        let actions = SelectionActions(
            selectedText: selectedText,
            paragraphRange: paragraphRange,
            block: block,
            alreadyHighlighted: alreadyHighlighted,
            onHighlight: { [weak self] in
                self?.addHighlight(block: block, paragraph: paragraph, range: paragraphRange)
            },
            onNote: { [weak self] in
                self?.openNoteEditor(block: block, paragraph: paragraph, range: paragraphRange)
            },
            onRemoveHighlight: { [weak self] in
                guard let self, let document = self.model.document else { return }
                self.annotationsStore.removeAnnotations(
                    document: document,
                    paragraphID: block.paragraphID,
                    overlapping: paragraphRange
                )
                self.refreshAfterAnnotationChange()
                self.hideSelectionBar()
            },
            onSearch: { [weak self] in
                self?.showSearch(initialQuery: selectedText)
            },
            onCopy: {
                UIPasteboard.general.string = selectedText
            },
            onShare: { [weak self] in
                self?.share(selectedText: selectedText)
            },
            onUnderstand: { [weak self] in
                guard let self else { return }
                self.hideSelectionBar()
                self.openHelp(block: block, passage: selectedText)
            },
            onListenDevice: { [weak self] in
                self?.playBlockOnDevice(block: block, text: selectedText,
                    highlightOffset: wholeParagraph ? 0 : paragraphRange.location - block.startUTF16, wholeParagraph: wholeParagraph)
            },
            onListenCloud: { [weak self] in
                self?.requestCloudSpeech(block: block, text: selectedText,
                    highlightOffset: wholeParagraph ? 0 : paragraphRange.location - block.startUTF16, wholeParagraph: wholeParagraph)
            },
            onDismiss: { [weak self] in
                guard let self else { return }
                self.hideSelectionBar()
                self.clearNativeSelection(in: self.containerView)
            }
        )
        let wasHidden = selectionBar.superview == nil
        selectionActions = actions
        selectionBar.configure(actions)
        if wasHidden {
            emptySelectionDock.isActive = false
            selectionDock.addArrangedSubview(selectionBar)
        }
        if wasHidden, selectionBar.window != nil, !UIAccessibility.isReduceMotionEnabled {
            selectionBar.alpha = 0.55
            UIView.animate(withDuration: 0.14, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut]) {
                self.selectionBar.alpha = 1
            }
        }
    }

    func hideSelectionBar() {
        selectionActions = nil
        selectionBar.removeFromSuperview()
        emptySelectionDock.isActive = true
    }

    private func clearNativeSelection(in view: UIView) {
        if let text = view as? BlockTextView, text.selectedRange.length > 0 {
            text.selectedRange = NSRange(location: text.selectedRange.location, length: 0)
        }
        view.subviews.filter { !$0.isHidden }.forEach(clearNativeSelection(in:))
    }

    private static func text(in paragraphText: String, range: NSRange) -> String {
        guard range.location != NSNotFound,
              let swiftRange = Range(range, in: paragraphText)
        else { return "" }
        return String(paragraphText[swiftRange])
    }

    /// Annotations changed: reload the scroll rows unconditionally and force
    /// the paged pages to recompose, so marks appear in both modes.
    private func refreshAfterAnnotationChange() {
        lastPageSignature = nil
        reloadVisibleBlocks()
        lineGuide.refresh()
    }

    private func addHighlight(block: ReadingBlock, paragraph: ReadingParagraph, range: NSRange) {
        guard let document = model.document else { return }
        do {
            _ = try annotationsStore.addAnnotation(
                document: document,
                paragraphID: paragraph.id,
                sectionIndex: Int(paragraph.sectionIndex),
                paragraphText: paragraph.text,
                range: range,
                note: nil
            )
            announceLocalChange("Resaltado guardado.")
        } catch {
            notice = "No se pudo guardar el resaltado. \(error.localizedDescription)"
        }
        refreshAfterAnnotationChange()
        hideSelectionBar()
        presentNotice()
    }

    private func openNoteEditor(block: ReadingBlock, paragraph: ReadingParagraph, range: NSRange) {
        presentNoteEditor(note: "", from: self) { [weak self] note in
            guard let self, let document = self.model.document else { return }
            do {
                _ = try self.annotationsStore.addAnnotation(
                    document: document,
                    paragraphID: paragraph.id,
                    sectionIndex: Int(paragraph.sectionIndex),
                    paragraphText: paragraph.text,
                    range: range,
                    note: note
                )
                self.announceLocalChange("Nota guardada. La encuentras en Contenidos.")
            } catch {
                self.notice = "No se pudo guardar la nota. \(error.localizedDescription)"
            }
            self.refreshAfterAnnotationChange()
            self.hideSelectionBar()
            self.presentNotice()
        }
    }

    private func presentNoteEditor(note: String, from presenter: UIViewController, onSave: @escaping (String) -> Void) {
        let editor = NoteEditorViewController.fromStoryboard(note: note)
        editor.onSave = onSave
        let navigation = UINavigationController(rootViewController: editor)
        navigation.modalPresentationStyle = .pageSheet
        if let sheet = navigation.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        presenter.present(navigation, animated: true)
    }

    private func share(selectedText: String) {
        let activity = UIActivityViewController(activityItems: [selectedText], applicationActivities: nil)
        activity.popoverPresentationController?.sourceView = view
        present(activity, animated: true)
    }

    /// Returns VoiceOver to the action that opened the help sheet, on the same
    /// active block, once the sheet has finished dismissing.
    private func restoreHelpFocus() {
        guard helpReturnBlockID != nil, let button = helpReturnButton else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            UIAccessibility.post(notification: .layoutChanged, argument: button)
        }
    }

    private func scheduleReminder() {
        guard let document = model.document, !isSchedulingReminder else { return }
        isSchedulingReminder = true
        Task { [weak self] in
            guard let self else { return }
            defer { self.isSchedulingReminder = false }
            do {
                try await ReadingReminder.schedule(for: document.id, title: document.title)
                self.notice = "Te recordaremos continuar la lectura en 24 horas."
            } catch {
                self.notice = error.localizedDescription
            }
            await MainActor.run {
                self.presentNotice()
                self.renderToolbar()
            }
        }
    }

    private var noticeText: String? {
        notice ?? model.errorMessage
    }

    private func presentNotice() {
        guard let text = noticeText else { return }
        let alert = UIAlertController(title: "Aviso", message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Aceptar", style: .cancel) { [weak self] _ in
            self?.notice = nil
            self?.model.clearError()
        })
        present(alert, animated: true)
    }

    // MARK: - Folio

    /// The visible page may differ from the audible paragraph when following is off.
    private var audibleSectionTitle: String? {
        guard let id = speech.activeBlockID ?? narrationStartBlockID,
              let paragraph = model.paragraphs.first(where: { $0.id == id.paragraphID }) else { return nil }
        let title = paragraph.sectionTitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        let section = model.sections.first { $0.index == Int(paragraph.sectionIndex) }?.title
        guard let candidate = title?.isEmpty == false ? title : section,
              !candidate.isEmpty, candidate != model.document?.title else { return nil }
        return candidate
    }

    private func showFolio() {
        guard let document = model.document, presentedViewController == nil, view.window != nil else { return }
        bottomBar.stopListeningGesture()
        let controller = ReaderFolioViewController.fromStoryboard(document: document) { [weak self] enabled in
            self?.setNarrationFollowing(enabled)
        }
        controller.onClose = { [weak self, weak controller] in
            guard let self, let controller else { return }
            controller.stopListeningGesture()
            dismiss(animated: true) { [weak self] in
                guard let self else { return }
                folio = nil
                if let control = bottomBar.folioExpandButton {
                    UIAccessibility.post(notification: .layoutChanged, argument: control)
                }
            }
        }
        controller.configure(state: bottomBarState(), section: audibleSectionTitle, followsNarration: followsNarration)
        folio = controller
        let navigation = UINavigationController(rootViewController: controller)
        navigation.modalPresentationStyle = .fullScreen
        present(navigation, animated: true)
    }

    // MARK: - Bottom bar state

    private func bottomBarState() -> ReaderBottomBarState {
        let playbackActive = speech.activeBlockID != nil || speech.isLoading || isFindingNarration
        let showsIndicator = displayMode == .page
        let selectedActions = pageSelectedActions()
        guard playbackActive || showsIndicator || speech.errorMessage != nil || selectedActions != nil
        else { return .hidden }

        var state = ReaderBottomBarState()
        if let error = speech.errorMessage {
            state.speechError = ReaderBottomBarState.SpeechError(
                message: error,
                onRetry: lastSpeechRequest != nil || narrationStartBlockID != nil ? { [weak self] in
                    self?.retrySpeech()
                } : nil,
                onClose: { [weak self] in
                    self?.speech.errorMessage = nil
                }
            )
        }
        if playbackActive {
            if let title = model.document?.title {
                state.folio = ReaderBottomBarState.Folio(title: title) { [weak self] in self?.showFolio() }
            }
            state.player = ReaderBottomBarState.PlayerState(
                speed: speech.speed,
                speedOptions: [0.75, 1.0, 1.25, 1.5],
                elapsed: speech.elapsed,
                remaining: speech.remaining,
                isLoading: speech.isLoading || isFindingNarration,
                isPlaying: speech.isPlaying,
                isFinished: speech.isFinished,
                canSkipBack: speech.canSkipBack,
                canSkipForward: speech.canSkipForward,
                onSpeed: { [weak self] value in self?.speech.setSpeed(value) },
                onSkipBack: { [weak self] in self?.speech.skip(bySeconds: -ParagraphSpeech.skipSeconds) },
                onPlayPause: { [weak self] in
                    guard let self else { return }
                    if self.speech.isFinished {
                        if let origin = self.narrationOrigin {
                            self.startNarration(from: origin.id, atOffset: origin.offset)
                        } else {
                            self.wantsListeningGesture = true
                            self.speech.replayFinished()
                        }
                    } else if self.speech.isPlaying {
                        self.speech.pause()
                    } else {
                        self.wantsListeningGesture = true
                        self.speech.resume()
                    }
                },
                onSkipForward: { [weak self] in self?.speech.skip(bySeconds: ParagraphSpeech.skipSeconds) },
                onStop: { [weak self] in
                    self?.stopSpeech()
                },
                supportsSeeking: speech.mode == .cloud,
                sourceLabel: speech.mode == .cloud ? "Deepgram" : "Voz del iPhone",
                isNarrating: narrationStartBlockID != nil
            )
        }
        if showsIndicator {
            if let contextLabel = model.sectionContextLabel {
                state.sectionCue = (label: contextLabel, isPDF: model.format == .pdf)
            }
            // Reserve the indicator before composing the first page. Using
            // pages here would size that composition with the Scroll viewport.
            if model.currentBlockID != nil { state.pageNumber = "Pág. \(visiblePageIndex + 1) del tramo" }
        }
        // The selected block's actions sit in the same predictable place in
        // both modes: this bottom bar row.
        state.selectedActions = playbackActive ? nil : selectedActions
        return state
    }

    private func retrySpeech() {
        if let narrationStartBlockID {
            let retryOffset = narrationOrigin.flatMap { $0.id == narrationStartBlockID ? $0.offset : nil } ?? 0
            startNarration(from: narrationStartBlockID, atOffset: retryOffset)
        } else if let request = lastSpeechRequest {
            if request.cloud {
                requestCloudSpeech(block: request.block, text: request.text, highlightOffset: request.highlightOffset,
                                   wholeParagraph: request.wholeParagraph)
            } else {
                playBlockOnDevice(block: request.block, text: request.text, highlightOffset: request.highlightOffset,
                                  wholeParagraph: request.wholeParagraph)
            }
        }
    }
}

/// Shared, process-wide dependencies: the UIKit counterpart of the SwiftUI
/// environment the reader used before the migration.
@MainActor
enum AppServices {
    static var context: NSManagedObjectContext?
    static var importer: ImportCoordinator?
    /// Whole-book audio preparation, consented per document at import or
    /// from the reader's audio sheet.
    static var audioPreparation: BookAudioPreparation?
}

// MARK: - Table data source

extension ReaderViewController: UITableViewDataSource {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        displayItems().count
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(
            withIdentifier: ReaderBlockCell.reuseIdentifier,
            for: indexPath
        ) as! ReaderBlockCell
        guard let item = blockItem(at: indexPath) else { return cell }
        cell.setReadingMargins(readerSettings.margins.inset)
        let wordRange = speechMark?.range(in: item.block)
        let isSpeaking = wordRange != nil
        let isSelected = selectedBlockID == item.block.id
        let block = item.block
        cell.content.configure(
            block: block,
            kind: item.kind,
            isSelected: isSelected,
            isSpeaking: isSpeaking,
            wordRange: wordRange,
            speechState: isSpeaking ? speechState() : nil,
            annotationRanges: annotationRanges(forBlock: block),
            preferredVoice: preferredSpeechVoice,
            showsInlineActions: false,
            showsInlineSpeechStatus: false,
            onSelect: { [weak self] in self?.selectBlock(block) },
            onListenDevice: { [weak self] in
                self?.playBlockOnDevice(block: block)
            },
            onListenCloud: { [weak self] in
                self?.requestCloudSpeech(block: block)
            },
            onUnderstand: { [weak self] in
                guard let self else { return }
                self.helpReturnButton = self.bottomBar.selectedUnderstandButton
                self.openHelp(block: block)
            }
        )
        cell.content.onSelectParagraph = { [weak self] in self?.selectParagraph(containing: block) }
        cell.content.onSelectionChanged = { [weak self] changedBlock, range in
            guard let self else { return }
            if let range {
                self.showSelectionActions(for: changedBlock, blockRange: range)
            } else if self.selectionActions?.block.id == changedBlock.id {
                self.hideSelectionBar()
            }
        }
        if item.block.id == helpReturnBlockID {
            self.helpReturnButton = bottomBar.selectedUnderstandButton
        }
        return cell
    }
}

extension ReaderViewController: UITableViewDelegate {
    func tableView(_ tableView: UITableView, heightForRowAt indexPath: IndexPath) -> CGFloat {
        UITableView.automaticDimension
    }

    /// The topmost visible block feeds the saved position, like the previous
    /// scroll-position binding: only when the visible block changes.
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === tableView,
              displayMode == .scroll, !isChangingReadingMode,
              !tableView.isHidden, !isApplyingReload,
              model.blockScrollRequest == lastHandledScrollRequest,
              scrollView.bounds.height > 0
        else { return }
        let previousHeight = lastScrollViewportHeight
        lastScrollViewportHeight = scrollView.bounds.height
        if let previousHeight, abs(previousHeight - scrollView.bounds.height) > 0.5,
           !scrollView.isTracking && !scrollView.isDecelerating {
            lineGuide.refresh()
            return
        }
        let topOffset = scrollView.contentOffset.y + tableView.adjustedContentInset.top + 1
        let distanceToEnd = tableView.contentSize.height + tableView.adjustedContentInset.bottom
            - scrollView.contentOffset.y - tableView.bounds.height
        if distanceToEnd < 120 {
            model.loadMoreAfter()
        }
        guard let indexPath = tableView.indexPathForRow(at: CGPoint(x: 0, y: topOffset)),
              let item = blockItem(at: indexPath),
              item.id != lastReportedTopBlock else {
            lineGuide.refresh()
            return
        }
        lastReportedTopBlock = item.id
        if pageAnchor?.firstBlockID != item.id { pageAnchor = nil }
        model.didScroll(to: item.id)
        lineGuide.refresh()
    }

    /// Bounded windows load at the edges; the resident paragraphs stay put so
    /// the saved position and citations keep their identity.
    func tableView(_ tableView: UITableView, willDisplay cell: UITableViewCell, forRowAt indexPath: IndexPath) {
        let items = displayItems()
        if indexPath.row == 0 {
            model.loadMoreBefore()
        }
        if indexPath.row == items.count - 1 {
            model.loadMoreAfter()
        }
    }

    func scrollViewDidScrollToTop(_ scrollView: UIScrollView) {
        guard scrollView === tableView, displayMode == .scroll, !isChangingReadingMode,
              !tableView.isHidden, !isApplyingReload,
              model.blockScrollRequest == lastHandledScrollRequest,
              let row = tableView.indexPathsForVisibleRows?.min(by: { $0.row < $1.row }),
              let item = blockItem(at: row) else { return }
        lastReportedTopBlock = item.id
        model.didScroll(to: item.id)
    }
}

// MARK: - Table cell

final class ReaderBlockCell: UITableViewCell {
    static let reuseIdentifier = "ReaderBlockCell"
    let content = ReaderBlockContentView()
    private lazy var leftMargin = content.leadingAnchor.constraint(equalTo: contentView.leadingAnchor)
    private lazy var rightMargin = content.trailingAnchor.constraint(equalTo: contentView.trailingAnchor)

    func setReadingMargins(_ margin: CGFloat) {
        leftMargin.constant = margin
        rightMargin.constant = -margin
    }

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        selectionStyle = .none
        backgroundColor = .clear
        contentView.backgroundColor = .clear
        isAccessibilityElement = false
        contentView.addSubview(content)
        // Without this, the content's zero-frame autoresizing constraints
        // (width 0, height 0, minY 0) fight the pins below and every row
        // self-sizes to a sliver with no visible text.
        content.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            content.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 20),
            leftMargin,
            rightMargin,
            content.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -2),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }
}

// MARK: - Table of contents sheet
// The section index now lives in `ReaderContentsViewController`
// (ReaderSheets.swift) together with bookmarks and the highlights/notes list.

// MARK: - Paged mode view

/// The horizontal, full-page reading surface. Pages come from
/// `ReaderPageLayout`, one swipe flips a whole page, and tap zones flip or
/// clear the selection.
final class PagedReaderView: UIView {
    private let scrollView = UIScrollView()
    private var pageViews: [ReaderPageContentView] = []
    private var installedPageIndices: Set<Int> = []
    private var isRecomposing = false
    var paperColor: UIColor = .systemBackground {
        didSet { scrollView.backgroundColor = paperColor }
    }
    struct PageChange {
        enum Source: String {
            case slide, paperTransition, instant, swipe
        }

        let index: Int
        let anchor: ReaderPageID
        let source: Source
    }

    var onPageChange: ((PageChange) -> Void)?
    var onPageTurnCancelled: (() -> Void)?
    var onBlockTap: ((ReadingBlock, ParagraphKind) -> Void)?
    var onSelectParagraph: ((ReadingBlock) -> Void)?
    var onSurfaceTap: ((CGPoint) -> Void)?
    var onPageSwipe: ((Int) -> Void)?
    var onSelectionChanged: ((ReadingBlock, NSRange?) -> Void)?
    /// The page-turn animation the reader renders. Reduce Motion always
    /// forces the nonanimated flip.
    var turnStyle: ReaderSettings.PageTurn = .slide {
        didSet { scrollView.panGestureRecognizer.isEnabled = turnStyle == .slide }
    }
    private var transitionSurface: UIView?
    private var pendingTurn: PageChange?
    private var isDraggingPages = false
    private var settledIndex: Int?
    private var lastConfirmation: PageChange?

    var hasPageTurnInProgress: Bool { pendingTurn != nil || isDraggingPages }

    var positionDiagnostic: String {
        "visible=\(visibleIndex()) target=\(String(describing: pendingTurn?.index)) "
            + "settled=\(String(describing: settledIndex)) confirmed=\(String(describing: lastConfirmation?.index)) "
            + "callback=\(lastConfirmation?.source.rawValue ?? "none") offset=\(scrollView.contentOffset) "
            + "size=\(bounds.size) turn=\(turnStyle.rawValue) paperTransition=\(transitionSurface != nil) drag=\(isDraggingPages)"
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        installContent()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        installContent()
    }

    private func installContent() {
        scrollView.isPagingEnabled = true
        scrollView.backgroundColor = paperColor
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.clipsToBounds = true
        scrollView.alwaysBounceHorizontal = false
        scrollView.delegate = self
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scrollView)

        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped(_:)))
        tap.cancelsTouchesInView = false
        scrollView.addGestureRecognizer(tap)
        let directions: [UISwipeGestureRecognizer.Direction] = [.left, .right]
        for direction in directions {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
            swipe.direction = direction
            swipe.cancelsTouchesInView = false
            scrollView.addGestureRecognizer(swipe)
        }

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    /// Displays the composed pages for the current window and reading anchor.
    /// `annotationsByBlock` carries the block-local highlight ranges so marks
    /// render in the paged mode too.
    func recompose(
        pages: [ReaderPage],
        anchor: Int?,
        annotationsByBlock: [ReadingBlockID: [NSRange]] = [:]
    ) {
        let width = bounds.width
        let height = bounds.height
        guard width > 40, height > 1 else { return }

        isRecomposing = true
        defer { isRecomposing = false }
        cancelTransition()
        settledIndex = nil
        installedPageIndices.removeAll()
        pageViews.forEach { $0.removeFromSuperview() }
        pageViews = pages.enumerated().map { index, page in
            let view = ReaderPageContentView(page: page, annotationsByBlock: annotationsByBlock)
            view.translatesAutoresizingMaskIntoConstraints = false
            view.onBlockTap = { [weak self] block, kind in self?.onBlockTap?(block, kind) }
            view.onSelectParagraph = { [weak self] block in self?.onSelectParagraph?(block) }
            view.onSelectionChanged = { [weak self] block, range in
                self?.onSelectionChanged?(block, range)
            }
            scrollView.addSubview(view)
            let leading = width * CGFloat(index)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor, constant: leading),
                view.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
                view.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor),
                view.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
            ])
            return view
        }
        scrollView.contentSize = CGSize(width: width * CGFloat(pages.count), height: height)

        preparePages(around: anchor ?? 0)
        scrollView.layoutIfNeeded()
        setPage(anchor ?? 0, animated: false)
    }

    func setPage(_ index: Int) {
        setPage(index, animated: true)
    }

    /// Moves to a page with the reader's chosen transition: slide, UIKit's
    /// curl transition, cross-dissolve fade, or an instant flip. Reduce
    /// Motion always flips without animation.
    func setPage(_ index: Int, animated: Bool) {
        guard pageViews.indices.contains(index) else { return }
        let width = max(bounds.width, 1)
        let target = CGPoint(x: width * CGFloat(index), y: 0)
        guard animated else {
            cancelTransition()
            preparePages(around: index)
            settledIndex = index
            scrollView.setContentOffset(target, animated: false)
            return
        }
        let previous = settledIndex ?? visibleIndex()
        guard !hasPageTurnInProgress, previous != index else { return }
        let style = UIAccessibility.isReduceMotionEnabled ? ReaderSettings.PageTurn.none : turnStyle
        let anchor = pageViews[index].pageID
        preparePages(around: index)
        switch style {
        case .slide:
            let change = PageChange(index: index, anchor: anchor, source: .slide)
            pendingTurn = change
            if abs(scrollView.contentOffset.x - target.x) <= 1 {
                confirmPage(change)
            } else {
                scrollView.setContentOffset(target, animated: true)
            }
        case .curl, .fade:
            let change = PageChange(index: index, anchor: anchor, source: .paperTransition)
            pendingTurn = change
            let effect: UIView.AnimationOptions = style == .fade ? .transitionCrossDissolve
                : index > previous ? .transitionCurlUp : .transitionCurlDown
            turnPaper(to: target, change: change, style: effect)
        case .none:
            scrollView.setContentOffset(target, animated: false)
            confirmPage(PageChange(index: index, anchor: anchor, source: .instant))
        }
    }

    /// UIKit transitions between two paper surfaces. The outgoing paper
    /// covers the live view while the incoming page is placed and drawn.
    /// The reader commits progress only once the new paper is visible.
    private func turnPaper(to target: CGPoint, change: PageChange, style: UIView.AnimationOptions) {
        let outgoing = scrollView.snapshotView(afterScreenUpdates: false)
        let surface = UIView(frame: bounds)
        surface.backgroundColor = paperColor
        surface.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        surface.accessibilityElementsHidden = true
        if let outgoing {
            outgoing.frame = surface.bounds
            surface.addSubview(outgoing)
            addSubview(surface)
        }
        scrollView.setContentOffset(target, animated: false)
        scrollView.layoutIfNeeded()
        guard let outgoing, let incoming = scrollView.snapshotView(afterScreenUpdates: true) else {
            surface.removeFromSuperview()
            confirmPage(change)
            return
        }
        incoming.frame = surface.bounds
        transitionSurface = surface
        UIView.transition(
            from: outgoing, to: incoming,
            duration: style == .transitionCrossDissolve ? 0.22 : 0.38,
            options: [style, .curveEaseInOut]
        ) { [weak self, weak surface] finished in
            guard let self, let surface, self.transitionSurface === surface else { return }
            if finished {
                self.confirmPage(change)
            } else {
                self.restoreSettledPage()
            }
        }
    }

    private func confirmPage(_ change: PageChange) {
        let expectedOffset = bounds.width * CGFloat(change.index)
        guard !isRecomposing, pageViews.indices.contains(change.index),
              pageViews[change.index].pageID == change.anchor,
              abs(scrollView.contentOffset.x - expectedOffset) <= 1 else {
            restoreSettledPage()
            return
        }
        cancelTransition()
        preparePages(around: change.index)
        settledIndex = change.index
        lastConfirmation = change
        onPageChange?(change)
    }

    func cancelPageTurn() {
        guard hasPageTurnInProgress else { return }
        restoreSettledPage()
    }

    private func restoreSettledPage() {
        if let settledIndex {
            setPage(settledIndex, animated: false)
        } else {
            cancelTransition()
        }
        onPageTurnCancelled?()
    }

    private func cancelTransition() {
        pendingTurn = nil
        isDraggingPages = false
        transitionSurface?.removeFromSuperview()
        transitionSurface = nil
    }

    private func visibleIndex() -> Int {
        guard bounds.width > 0 else { return 0 }
        return Int(round(scrollView.contentOffset.x / bounds.width))
    }

    private func preparePages(around index: Int) {
        let first = max(index - 2, 0)
        let last = min(index + 2, pageViews.count - 1)
        guard first <= last else { return }
        let wanted = Set(first...last)
        guard installedPageIndices != wanted else { return }
        for old in installedPageIndices.subtracting(wanted) { pageViews[old].unmountReadingContent() }
        for new in wanted.subtracting(installedPageIndices).sorted() { pageViews[new].mountReadingContent() }
        installedPageIndices = wanted
    }

    func updateSpeech(mark: ReaderSpeechMark?, state: (label: String, symbol: String)?) {
        for index in installedPageIndices {
            pageViews[index].updateSpeech(mark: mark, state: state)
        }
    }

    @objc private func tapped(_ gesture: UITapGestureRecognizer) {
        let location = gesture.location(in: self)
        if let hitView = scrollView.hitTest(convert(location, to: scrollView), with: nil),
           hitView.selfOrAncestor(ofType: ReaderBlockContentView.self) != nil {
            return
        }
        onSurfaceTap?(location)
    }

    @objc private func swiped(_ gesture: UISwipeGestureRecognizer) {
        guard turnStyle != .slide else { return }
        onPageSwipe?(gesture.direction == .left ? 1 : -1)
    }
}

extension PagedReaderView: UIScrollViewDelegate {
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !isRecomposing, scrollView.isTracking || scrollView.isDecelerating else { return }
        preparePages(around: visibleIndex())
    }

    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        guard !isRecomposing else { return }
        pendingTurn = nil
        isDraggingPages = true
    }

    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        confirmDraggedPage()
    }

    func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { confirmDraggedPage() }
    }

    func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        guard let pendingTurn, pendingTurn.source == .slide else { return }
        confirmPage(pendingTurn)
    }

    private func confirmDraggedPage() {
        guard isDraggingPages, !isRecomposing else { return }
        let index = visibleIndex()
        guard pageViews.indices.contains(index), index != settledIndex else {
            restoreSettledPage()
            return
        }
        confirmPage(PageChange(index: index, anchor: pageViews[index].pageID, source: .swipe))
    }
}

extension UIView {
    func selfOrAncestor(ofType type: UIView.Type) -> UIView? {
        var current: UIView? = self
        while let view = current {
            if Swift.type(of: view) == type || view.isKind(of: type) {
                return view
            }
            current = view.superview
        }
        return nil
    }
}
/// One composed page with its display slices and measured leading gaps.
final class ReaderPageContentView: UIView {
    var onBlockTap: ((ReadingBlock, ParagraphKind) -> Void)?
    var onSelectParagraph: ((ReadingBlock) -> Void)?
    var onSelectionChanged: ((ReadingBlock, NSRange?) -> Void)?
    private var contentViews: [(view: ReaderBlockContentView, item: ReaderPageItem)] = []
    private var overflowView: UIScrollView?
    private let page: ReaderPage
    var pageID: ReaderPageID { page.id }
    private let annotationsByBlock: [ReadingBlockID: [NSRange]]

    init(
        page: ReaderPage,
        annotationsByBlock: [ReadingBlockID: [NSRange]] = [:]
    ) {
        self.page = page
        self.annotationsByBlock = annotationsByBlock
        super.init(frame: .zero)
    }

    func mountReadingContent() {
        guard overflowView == nil else { return }
        let overflow = UIScrollView()
        overflowView = overflow
        overflow.translatesAutoresizingMaskIntoConstraints = false
        overflow.showsVerticalScrollIndicator = false
        overflow.isDirectionalLockEnabled = true
        overflow.scrollsToTop = false
        let paper = UIView()
        paper.translatesAutoresizingMaskIntoConstraints = false
        addSubview(overflow)
        overflow.addSubview(paper)
        NSLayoutConstraint.activate([
            overflow.topAnchor.constraint(equalTo: topAnchor),
            overflow.bottomAnchor.constraint(equalTo: bottomAnchor),
            overflow.leadingAnchor.constraint(equalTo: leadingAnchor),
            overflow.trailingAnchor.constraint(equalTo: trailingAnchor),
            paper.topAnchor.constraint(equalTo: overflow.contentLayoutGuide.topAnchor),
            paper.bottomAnchor.constraint(equalTo: overflow.contentLayoutGuide.bottomAnchor),
            paper.leadingAnchor.constraint(equalTo: overflow.contentLayoutGuide.leadingAnchor),
            paper.trailingAnchor.constraint(equalTo: overflow.contentLayoutGuide.trailingAnchor),
            paper.widthAnchor.constraint(equalTo: overflow.frameLayoutGuide.widthAnchor),
        ])
        var lastView: UIView?
        for item in page.items {
            let content = ReaderBlockContentView()
            content.translatesAutoresizingMaskIntoConstraints = false
            paper.addSubview(content)
            contentViews.append((content, item))

            if item.kind == .image {
                content.configure(
                    block: item.renderedBlock,
                    kind: item.kind,
                    isSelected: false,
                    isSpeaking: false,
                    wordRange: nil,
                    speechState: nil,
                    showsInlineActions: false,
                    onSelect: {},
                    onListenDevice: {},
                    onListenCloud: {},
                    onUnderstand: {}
                )
            } else {
                content.configure(
                    block: item.renderedBlock,
                    kind: item.kind,
                    isSelected: false,
                    isSpeaking: false,
                    wordRange: nil,
                    speechState: nil,
                    annotationRanges: (annotationsByBlock[item.id] ?? []).compactMap(item.renderedRange(forBlockRange:)),
                    showsInlineActions: false,
                    onSelect: { [weak self] in self?.onBlockTap?(item.block, item.kind) },
                    onListenDevice: {},
                    onListenCloud: {},
                    onUnderstand: {}
                )
            }
            content.onSelectionChanged = { [weak self] block, range in
                self?.onSelectionChanged?(block, range)
            }
            content.onSelectParagraph = { [weak self] in self?.onSelectParagraph?(item.block) }

            let topConstraint: NSLayoutConstraint
            if let lastView {
                topConstraint = content.topAnchor.constraint(
                    equalTo: lastView.bottomAnchor,
                    constant: item.leadingGap
                )
            } else {
                topConstraint = content.topAnchor.constraint(
                    equalTo: paper.topAnchor,
                    constant: ReaderPageLayout.topInset
                )
            }
            NSLayoutConstraint.activate([
                topConstraint,
                content.leadingAnchor.constraint(equalTo: paper.leadingAnchor, constant: page.marginInset),
                content.trailingAnchor.constraint(equalTo: paper.trailingAnchor, constant: -page.marginInset),
            ])
            if item.kind == .image {
                // A figure never outgrows the estimated budget the page was
                // composed with; the aspect-fit drawing letterboxes the rest.
                content.heightAnchor.constraint(
                    lessThanOrEqualToConstant: item.estimatedHeight
                ).isActive = true
            } else {
                content.heightAnchor.constraint(equalToConstant: item.estimatedHeight).isActive = true
            }
            lastView = content
        }
        if let lastView {
            paper.bottomAnchor.constraint(equalTo: lastView.bottomAnchor, constant: ReaderPageLayout.bottomInset).isActive = true
        }
    }

    func unmountReadingContent() {
        overflowView?.removeFromSuperview()
        overflowView = nil
        contentViews.removeAll(keepingCapacity: true)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    func updateSpeech(mark: ReaderSpeechMark?, state: (label: String, symbol: String)?) {
        for (view, item) in contentViews {
            let visibleWord = mark.flatMap { $0.range(in: item.block) }.flatMap(item.renderedRange(forBlockRange:))
            let speaking = visibleWord != nil
            if speaking || view.isShowingSpeech {
                view.updateSpeech(
                    wordRange: speaking ? visibleWord : nil,
                    speechState: speaking ? state : nil,
                    showsInlineStatus: false
                )
            }
        }
    }
}

// Component XIBs use the existing view as File's Owner and a plain UIView root.
private func loadReaderComponentNib(_ name: String, into owner: UIView) {
    // UITableView owns the footer's frame; the other components use Auto Layout.
    owner.translatesAutoresizingMaskIntoConstraints = name == "ReaderFooterView"
    let bundle = Bundle(for: type(of: owner))
    guard let content = UINib(nibName: name, bundle: bundle)
        .instantiate(withOwner: owner, options: nil).first as? UIView else {
        preconditionFailure("Missing reader component XIB: \(name)")
    }
    content.translatesAutoresizingMaskIntoConstraints = false
    owner.addSubview(content)
    NSLayoutConstraint.activate([
        content.topAnchor.constraint(equalTo: owner.topAnchor),
        content.leadingAnchor.constraint(equalTo: owner.leadingAnchor),
        content.trailingAnchor.constraint(equalTo: owner.trailingAnchor),
        content.bottomAnchor.constraint(equalTo: owner.bottomAnchor),
    ])
}

// MARK: - Footer

/// The footer after the text: import state, recoverable imports, and the
/// bounded on-device OCR entry for scanned PDF pages.
final class ReaderFooterView: UIView {
    @IBOutlet private var statusStack: UIStackView!
    @IBOutlet private var emptySpinner: UIActivityIndicatorView!
    @IBOutlet private var emptyLabel: UILabel!
    @IBOutlet private var scannedNoticeLabel: UILabel!
    @IBOutlet private var scannedNoticeIcon: UIImageView!
    @IBOutlet private var scannedHeader: UIStackView!
    @IBOutlet private var importErrorLabel: UILabel!
    @IBOutlet private var importProgress: UIProgressView!
    @IBOutlet private var importProgressLabel: UILabel!
    @IBOutlet private var cancelImportButton: UIButton!
    @IBOutlet private var continueImportButton: UIButton!
    @IBOutlet private var ocrBox: UIView!
    @IBOutlet private var ocrTitleRow: UIStackView!
    @IBOutlet private var ocrTitle: UILabel!
    @IBOutlet private var ocrIcon: UIImageView!
    @IBOutlet private var ocrContent: UIStackView!
    @IBOutlet private var ocrDetailLabel: UILabel!
    @IBOutlet private var ocrButton: UIButton!
    private var importAction: (() -> Void)?
    private var cancelAction: (() -> Void)?
    private var ocrAction: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        loadReaderComponentNib("ReaderFooterView", into: self)
        configureLoadedViews()
    }
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        loadReaderComponentNib("ReaderFooterView", into: self)
        configureLoadedViews()
    }

    private func configureLoadedViews() {
        emptyLabel.font = MargenTheme.TabContent.font(.subheadline); emptyLabel.textColor = .secondaryLabel
        emptyLabel.numberOfLines = 0; emptyLabel.adjustsFontForContentSizeCategory = true; emptyLabel.text = "Preparando el primer tramo…"
        scannedNoticeIcon.contentMode = .center; scannedNoticeIcon.tintColor = .secondaryLabel
        scannedNoticeLabel.font = MargenTheme.TabContent.font(.subheadline); scannedNoticeLabel.textColor = .secondaryLabel
        scannedNoticeLabel.numberOfLines = 0; scannedNoticeLabel.adjustsFontForContentSizeCategory = true
        importErrorLabel.font = MargenTheme.TabContent.font(.footnote); importErrorLabel.textColor = .secondaryLabel
        importErrorLabel.numberOfLines = 0; importErrorLabel.adjustsFontForContentSizeCategory = true
        importProgressLabel.font = MargenTheme.TabContent.font(.footnote); importProgressLabel.textColor = .secondaryLabel
        importProgressLabel.numberOfLines = 0; importProgressLabel.adjustsFontForContentSizeCategory = true
        cancelImportButton.setTitle("Cancelar importación", for: .normal); cancelImportButton.setTitleColor(.systemRed, for: .normal)
        cancelImportButton.titleLabel?.font = MargenTheme.TabContent.font(.footnote); cancelImportButton.contentHorizontalAlignment = .left
        continueImportButton.setTitle("Continuar importación", for: .normal); continueImportButton.setTitleColor(MargenTheme.TabContent.accentText, for: .normal)
        continueImportButton.titleLabel?.font = MargenTheme.TabContent.font(.footnote, weight: .semibold); continueImportButton.contentHorizontalAlignment = .left
        MargenTheme.Interface.card(ocrBox, fill: MargenTheme.Interface.warning)
        ocrBox.widthAnchor.constraint(equalTo: statusStack.layoutMarginsGuide.widthAnchor).isActive = true
        ocrTitle.font = MargenTheme.TabContent.font(.subheadline, weight: .semibold); ocrTitle.adjustsFontForContentSizeCategory = true; ocrTitle.numberOfLines = 0
        ocrIcon.image = UIImage(systemName: "text.viewfinder"); ocrIcon.tintColor = MargenTheme.TabContent.accentText
        ocrIcon.setContentCompressionResistancePriority(.required, for: .horizontal)
        ocrDetailLabel.font = MargenTheme.TabContent.font(.footnote); ocrDetailLabel.textColor = .secondaryLabel
        ocrDetailLabel.numberOfLines = 0; ocrDetailLabel.adjustsFontForContentSizeCategory = true
        ocrButton.setTitle("Reconocer hasta \(ScannedPageOCR.maxPagesPerBatch) páginas", for: .normal)
        ocrButton.setTitleColor(MargenTheme.TabContent.accentText, for: .normal); ocrButton.titleLabel?.font = MargenTheme.TabContent.font(.footnote, weight: .semibold)
        ocrButton.titleLabel?.numberOfLines = 0; ocrButton.titleLabel?.adjustsFontForContentSizeCategory = true; ocrButton.contentHorizontalAlignment = .left
        cancelImportButton.addAction(UIAction { [weak self] _ in self?.cancelAction?() }, for: .primaryActionTriggered)
        continueImportButton.addAction(UIAction { [weak self] _ in self?.importAction?() }, for: .primaryActionTriggered)
        ocrButton.addAction(UIAction { [weak self] _ in self?.ocrAction?() }, for: .primaryActionTriggered)
    }

    func configure(
        document: ReadingDocument,
        format: ReadingFormat,
        residentWindowEmpty: Bool,
        missingPages: [Int],
        sourceURL: URL?,
        isActiveImport: Bool,
        importer: ImportCoordinator?,
        context: NSManagedObjectContext?
    ) {
        emptySpinner.isHidden = true
        emptyLabel.isHidden = true
        scannedHeader.isHidden = true
        importErrorLabel.isHidden = true
        importProgress.isHidden = true
        importProgressLabel.isHidden = true
        cancelImportButton.isHidden = true
        continueImportButton.isHidden = true
        ocrBox.isHidden = true
        cancelAction = nil
        importAction = nil
        ocrAction = nil

        let state = document.importState

        if residentWindowEmpty, state == .importing {
            emptySpinner.startAnimating()
            emptySpinner.isHidden = false
            emptyLabel.isHidden = false
        } else if residentWindowEmpty, format == .pdf, !missingPages.isEmpty {
            scannedNoticeIcon.image = UIImage(systemName: "text.viewfinder")
            scannedNoticeLabel.text = "Este PDF parece escaneado. Puedes reconocer unas pocas páginas a la vez en el dispositivo."
            scannedHeader.isHidden = false
        } else if residentWindowEmpty, state == .failed {
            importErrorLabel.text = document.importError ?? "No se pudo preparar el texto."
            importErrorLabel.isHidden = false
        }

        if state == .importing {
            importProgress.isHidden = false
            importProgress.setProgress(
                document.importTotal > 0
                    ? Float(min(1, Double(document.importCursor) / Double(document.importTotal)))
                    : 0,
                animated: true
            )
            importProgressLabel.text = "Importando \(document.importCursor) de \(document.importTotal). Puedes seguir leyendo lo disponible."
            importProgressLabel.isHidden = false
            if isActiveImport {
                cancelImportButton.isHidden = false
                cancelAction = { importer?.cancel() }
            }
        } else if state == .partial || state == .failed {
            importErrorLabel.text = document.importError ?? "La importación quedó incompleta."
            importErrorLabel.isHidden = false
            continueImportButton.isHidden = false
            importAction = { [weak importer] in
                guard let importer, let context else { return }
                importer.resume(
                    documentID: document.id,
                    context: context,
                    title: document.title,
                    completed: Int(document.importCursor),
                    total: Int(document.importTotal)
                )
            }
        }

        if format == .pdf, state != .importing, !missingPages.isEmpty, sourceURL != nil {
            let group = ScannedPageOCR.nextGroup(from: missingPages)
            let list = group.map { String($0 + 1) }.joined(separator: ", ")
            ocrDetailLabel.text = "Páginas \(list). Se procesarán solo estas en el dispositivo."
            ocrBox.isHidden = false
            ocrAction = { [weak self] in self?.onRecognizePages?() }
        }
    }

    var onRecognizePages: (() -> Void)?
}

// MARK: - Bottom controls

/// The selected block's Escuchar/Entender actions in the bottom bar, the same
/// predictable place in scroll and paged modes.
struct SelectedBlockActions {
    let title: String
    /// "device" or "cloud": the reader's last chosen voice, shown first and
    /// checked in the Escuchar menu.
    let preferredVoice: String
    let onListenDevice: () -> Void
    let onListenCloud: () -> Void
    let onUnderstand: () -> Void
}

/// Everything the bottom control area needs to render this frame. An empty
/// state removes the bar entirely, like the previous `safeAreaInset`.
struct ReaderBottomBarState {
    struct PlayerState {
        let speed: Double
        let speedOptions: [Double]
        let elapsed: TimeInterval
        let remaining: TimeInterval?
        let isLoading: Bool
        let isPlaying: Bool
        /// Natural completion: the central button becomes Repetir, replaying
        /// the same passage from cached or on-device audio.
        let isFinished: Bool
        let canSkipBack: Bool
        let canSkipForward: Bool
        let onSpeed: (Double) -> Void
        let onSkipBack: () -> Void
        let onPlayPause: () -> Void
        let onSkipForward: () -> Void
        let onStop: () -> Void
        var supportsSeeking = true
        var sourceLabel: String? = nil
        var isNarrating = false

        var statusTitle: String {
            if isLoading { return "Preparando audio…" }
            if isFinished { return isNarrating ? "Narración terminada" : "Fragmento terminado" }
            if isNarrating { return isPlaying ? "Narrando desde aquí" : "Narración en pausa" }
            return isPlaying ? "Reproduciendo fragmento" : "Fragmento en pausa"
        }

        var primaryActionTitle: String {
            isFinished ? "Repetir" : (isPlaying ? "Pausar" : "Reanudar")
        }

        var primaryActionSymbol: String {
            isFinished ? "arrow.counterclockwise" : (isPlaying ? "pause.fill" : "play.fill")
        }
    }

    struct Folio {
        let title: String
        let onExpand: () -> Void
    }

    struct SpeechError {
        let message: String
        let onRetry: (() -> Void)?
        let onClose: () -> Void
    }

    var speechError: SpeechError?
    var player: PlayerState?
    var folio: Folio?
    var sectionCue: (label: String, isPDF: Bool)?
    var pageNumber: String?
    var selectedActions: SelectedBlockActions?

    static let hidden = ReaderBottomBarState()
    var isHidden: Bool {
        speechError == nil && player == nil && sectionCue == nil && pageNumber == nil && selectedActions == nil
    }
}

/// Preparing, speaking, paused and stopped each read at a glance; a failed
/// request moves to the error row with retry. Playback controls keep at
/// least 44 pt of touch area.
final class ReaderBottomBarView: UIView {
    @IBOutlet private var contentStack: UIStackView!
    @IBOutlet private var errorRow: ReaderSpeechErrorRow!
    @IBOutlet private var playerRow: ReaderPlayerBarView!
    private var folioRow: ReaderFolioCompactView?
    @IBOutlet private var selectedActionsRow: ReaderSelectedActionsRow!
    @IBOutlet private var indicatorRow: ReaderPageIndicatorView!

    var indicatorHeight: CGFloat { indicatorRow.isHidden ? 0 : indicatorRow.bounds.height }
    override init(frame: CGRect) {
        super.init(frame: frame)
        loadReaderComponentNib("ReaderBottomBarView", into: self)
    }
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        loadReaderComponentNib("ReaderBottomBarView", into: self)
    }

    func configure(state: ReaderBottomBarState) {
        isHidden = state.isHidden
        errorRow.isHidden = state.speechError == nil
        indicatorRow.isHidden = state.pageNumber == nil && state.sectionCue == nil
        selectedActionsRow.isHidden = state.selectedActions == nil
        if let error = state.speechError {
            errorRow.configure(error)
        }
        let selectedPlayer: UIView?
        if let player = state.player, let folio = state.folio {
            let row = folioRow ?? ReaderFolioCompactView()
            folioRow = row
            row.configure(player, folio: folio)
            selectedPlayer = row
        } else if let player = state.player {
            playerRow.configure(player)
            selectedPlayer = playerRow
        } else {
            selectedPlayer = nil
        }
        if playerRow !== selectedPlayer { playerRow.removeFromSuperview() }
        if let folioRow, folioRow !== selectedPlayer { folioRow.removeFromSuperview() }
        if let selectedPlayer, selectedPlayer.superview == nil {
            if selectedPlayer === folioRow {
                contentStack.addArrangedSubview(selectedPlayer)
            } else {
                contentStack.insertArrangedSubview(selectedPlayer, at: 1)
            }
        }
        indicatorRow.configure(cue: state.sectionCue, pageNumber: state.pageNumber)
        if let actions = state.selectedActions {
            selectedActionsRow.configure(actions)
        }
        invalidateIntrinsicContentSize()
    }

    /// Cheap in-place refresh while a chunk plays: only the time readouts.
    func updatePlayback(elapsed: TimeInterval, remaining: TimeInterval?) {
        guard playerRow.superview != nil else { return }
        playerRow.updatePlayback(elapsed: elapsed, remaining: remaining)
    }

    var folioExpandButton: UIButton? {
        guard let folioRow, folioRow.superview != nil else { return nil }
        return folioRow.expandButton
    }

    func playListeningGesture() {
        guard let folioRow, folioRow.superview != nil else { return }
        folioRow.playListeningGesture()
    }

    func stopListeningGesture() {
        folioRow?.stopListeningGesture()
    }

    /// Where VoiceOver returns after a sheet closes: the bar's Entender
    /// button for the selected block.
    var selectedUnderstandButton: UIButton {
        selectedActionsRow.understandButton
    }

    func setSelectedActions(_ actions: SelectedBlockActions?) {
        selectedActionsRow.isHidden = actions == nil
        if let actions {
            selectedActionsRow.configure(actions)
        }
    }
}

/// Art and transport share a row at standard sizes. At accessibility sizes,
/// the complete document title and state take the full width above controls.
private final class ReaderFolioCompactView: UIView {
    private typealias Style = MargenTheme.Companion

    @IBOutlet private var artContainer: UIImageView!
    private var art: MargiView!
    @IBOutlet private var portrait: UIStackView!
    @IBOutlet private var transport: UIStackView!
    @IBOutlet private var titleLabel: UILabel!
    @IBOutlet private var statusLabel: UILabel!
    @IBOutlet private var playButton: UIButton!
    @IBOutlet private var stopButton: UIButton!
    @IBOutlet var expandButton: UIButton!
    @IBOutlet private var row: UIStackView!
    @IBOutlet private var copyStack: UIStackView!
    private var player: ReaderBottomBarState.PlayerState?
    private var folio: ReaderBottomBarState.Folio?

    override init(frame: CGRect) {
        super.init(frame: frame)
        loadReaderComponentNib("ReaderFolioCompactView", into: self)
        configureLoadedViews()
    }
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        loadReaderComponentNib("ReaderFolioCompactView", into: self)
        configureLoadedViews()
    }

    private func configureLoadedViews() {
        accessibilityIdentifier = "reader.folio.compact"
        artContainer.image = nil
        art = MargiView(context: .listening)
        art.translatesAutoresizingMaskIntoConstraints = false
        artContainer.addSubview(art)
        NSLayoutConstraint.activate([
            art.topAnchor.constraint(equalTo: artContainer.topAnchor), art.leadingAnchor.constraint(equalTo: artContainer.leadingAnchor),
            art.trailingAnchor.constraint(equalTo: artContainer.trailingAnchor), art.bottomAnchor.constraint(equalTo: artContainer.bottomAnchor),
            art.widthAnchor.constraint(equalToConstant: 42), art.heightAnchor.constraint(equalToConstant: 42),
        ])
        Style.Typography.style(titleLabel, as: .subheadline, weight: .bold); Style.Typography.style(statusLabel, as: .caption1)
        titleLabel.accessibilityIdentifier = "reader.folio.compact.title"; statusLabel.accessibilityIdentifier = "reader.audio.status"
        statusLabel.textColor = Style.muted
        portrait.alignment = .center; portrait.spacing = 7
        transport.alignment = .center; transport.spacing = 0
        row.spacing = 4; row.directionalLayoutMargins = .init(top: 5, leading: 8, bottom: 5, trailing: 8)
        row.isLayoutMarginsRelativeArrangement = true
        MargenTheme.Interface.card(row, fill: Style.surface, radius: 18)
        playButton.backgroundColor = Style.marker; playButton.tintColor = Style.ink
        stopButton.setImage(UIImage(systemName: "stop.fill"), for: .normal); stopButton.accessibilityLabel = "Detener"; stopButton.tintColor = Style.text
        let glyph = UIImage(systemName: "chevron.up.2") ?? UIImage(systemName: "chevron.up")
        expandButton.setImage(glyph?.withRenderingMode(.alwaysTemplate), for: .normal); expandButton.accessibilityLabel = "Abrir reproductor"
        expandButton.accessibilityIdentifier = "reader.folio.expand"; expandButton.tintColor = Style.text
        let controls: [UIButton] = [playButton, stopButton, expandButton]
        for button in controls {
            button.layer.cornerRadius = 22
        }
        playButton.addAction(UIAction { [weak self] _ in self?.player?.onPlayPause() }, for: .primaryActionTriggered)
        stopButton.addAction(UIAction { [weak self] _ in self?.player?.onStop() }, for: .primaryActionTriggered)
        expandButton.addAction(UIAction { [weak self] _ in self?.folio?.onExpand() }, for: .primaryActionTriggered)
        updateLayout()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: ReaderFolioCompactView, _) in view.updateLayout() }
    }

    private func updateLayout() {
        let accessible = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        row.axis = accessible ? .vertical : .horizontal
        row.alignment = accessible ? .fill : .center
        // Reserve space for the live text at accessibility sizes without
        // reducing the three transport touch targets.
        titleLabel.numberOfLines = accessible ? 2 : 1
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.numberOfLines = accessible ? 0 : 2
    }

    func configure(_ player: ReaderBottomBarState.PlayerState, folio: ReaderBottomBarState.Folio) {
        self.player = player
        self.folio = folio
        titleLabel.text = folio.title
        statusLabel.text = player.statusTitle
        statusLabel.accessibilityLabel = [player.statusTitle, player.sourceLabel].compactMap { $0 }.joined(separator: ". ")
        playButton.setImage(UIImage(systemName: player.primaryActionSymbol), for: .normal)
        playButton.accessibilityLabel = player.primaryActionTitle
        playButton.isEnabled = !player.isLoading
        playButton.backgroundColor = player.isLoading ? Style.disabledFill : Style.marker
    }

    func playListeningGesture() { art.play(.listening) }
    func stopListeningGesture() { art.stopGesture() }
}

/// A failed request is its own state: what failed, the cause, and the next
/// action. Cloud retries pass through the same explicit consent.
final class ReaderSpeechErrorRow: UIView {
    @IBOutlet private var titleLabel: UILabel!
    @IBOutlet private var messageLabel: UILabel!
    @IBOutlet private var icon: UIImageView!
    @IBOutlet private var titleRow: UIStackView!
    @IBOutlet private var retryButton: UIButton!
    @IBOutlet private var closeButton: UIButton!
    @IBOutlet private var actionsRow: UIStackView!
    @IBOutlet private var stack: UIStackView!
    private static let retryActionID = UIAction.Identifier("ReaderSpeechErrorRow.retry")
    private static let closeActionID = UIAction.Identifier("ReaderSpeechErrorRow.close")

    override init(frame: CGRect) {
        super.init(frame: frame)
        loadReaderComponentNib("ReaderSpeechErrorRow", into: self)
        configureLoadedViews()
    }
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        loadReaderComponentNib("ReaderSpeechErrorRow", into: self)
        configureLoadedViews()
    }
    private func configureLoadedViews() {
        titleLabel.text = "No se pudo reproducir el audio"; titleLabel.textColor = MargenTheme.Companion.destructiveText
        titleLabel.accessibilityIdentifier = "reader.audio.error.title"; titleLabel.numberOfLines = 0
        titleLabel.font = MargenTheme.TabContent.font(.footnote, weight: .semibold); titleLabel.adjustsFontForContentSizeCategory = true
        messageLabel.font = MargenTheme.TabContent.font(.caption1); messageLabel.textColor = MargenTheme.Companion.text
        messageLabel.accessibilityIdentifier = "reader.audio.error.message"; messageLabel.numberOfLines = 0; messageLabel.adjustsFontForContentSizeCategory = true
        icon.image = UIImage(systemName: "exclamationmark.triangle"); icon.tintColor = MargenTheme.Companion.destructiveText
        icon.contentMode = .center; icon.accessibilityElementsHidden = true
        retryButton.setTitle("Reintentar", for: .normal); retryButton.tintColor = MargenTheme.Companion.destructiveText
        retryButton.titleLabel?.font = MargenTheme.TabContent.font(.footnote, weight: .semibold); retryButton.titleLabel?.adjustsFontForContentSizeCategory = true
        retryButton.contentHorizontalAlignment = .leading; closeButton.setTitle("Cerrar", for: .normal)
        closeButton.tintColor = MargenTheme.Companion.text; closeButton.titleLabel?.font = MargenTheme.TabContent.font(.footnote)
        closeButton.titleLabel?.adjustsFontForContentSizeCategory = true; closeButton.contentHorizontalAlignment = .leading
        MargenTheme.Interface.card(stack, fill: MargenTheme.Companion.errorFill)
        stack.isLayoutMarginsRelativeArrangement = true
        stack.layoutMargins = UIEdgeInsets(top: 8, left: 16, bottom: 8, right: 16)
        updateActionsLayout(); registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (row: ReaderSpeechErrorRow, _) in row.updateActionsLayout() }
    }

    private func updateActionsLayout() {
        let accessible = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        actionsRow.axis = accessible ? .vertical : .horizontal
        actionsRow.distribution = accessible ? .fill : .fillEqually
        actionsRow.spacing = accessible ? 2 : MargenTheme.Spacing.l
    }

    func configure(_ error: ReaderBottomBarState.SpeechError) {
        messageLabel.text = error.message
        retryButton.isHidden = error.onRetry == nil
        retryButton.removeAction(identifiedBy: Self.retryActionID, for: .primaryActionTriggered)
        if let retry = error.onRetry {
            retryButton.addAction(
                UIAction(identifier: Self.retryActionID) { _ in retry() },
                for: .primaryActionTriggered
            )
        }
        closeButton.removeAction(identifiedBy: Self.closeActionID, for: .primaryActionTriggered)
        closeButton.addAction(
            UIAction(identifier: Self.closeActionID) { _ in error.onClose() },
            for: .primaryActionTriggered
        )
    }
}

/// The player bar: speed menu, elapsed and remaining time, ±15-second skips,
/// the central play/pause circle, and stop.
final class ReaderPlayerBarView: UIView {
    @IBOutlet private var speedButton: UIButton!
    @IBOutlet private var elapsedLabel: UILabel!
    @IBOutlet private var skipBackButton: UIButton!
    @IBOutlet private var playPauseButton: UIButton!
    @IBOutlet private var skipForwardButton: UIButton!
    @IBOutlet private var remainingLabel: UILabel!
    @IBOutlet private var stopButton: UIButton!
    @IBOutlet private var statusLabel: UILabel!
    @IBOutlet private var timeline: UIStackView!
    @IBOutlet private var timelineRow: UIView!
    @IBOutlet private var metadata: UIStackView!
    @IBOutlet private var details: UIStackView!
    @IBOutlet private var transport: UIStackView!
    @IBOutlet private var speedRow: UIStackView!
    @IBOutlet private var stack: UIStackView!
    @IBOutlet private var elapsedWidth: NSLayoutConstraint!
    @IBOutlet private var remainingWidth: NSLayoutConstraint!
    @IBOutlet private var speedWidth: NSLayoutConstraint!
    @IBOutlet private var cardLeading: NSLayoutConstraint!
    @IBOutlet private var cardTrailing: NSLayoutConstraint!

    private var state: ReaderBottomBarState.PlayerState?
    private var isFolioTransport = false
    private var playDiameter: CGFloat { isFolioTransport ? 64 : 48 }
    @IBOutlet private var playWidth: NSLayoutConstraint!
    @IBOutlet private var playHeight: NSLayoutConstraint!

    override init(frame: CGRect) {
        super.init(frame: frame)
        loadReaderComponentNib("ReaderPlayerBarView", into: self)
        configureLoadedViews()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        loadReaderComponentNib("ReaderPlayerBarView", into: self)
        configureLoadedViews()
    }

    private func configureLoadedViews() {
        speedButton.titleLabel?.font = MargenTheme.TabContent.font(.subheadline, weight: .semibold)
        speedButton.titleLabel?.adjustsFontForContentSizeCategory = true
        speedButton.showsMenuAsPrimaryAction = true
        speedButton.accessibilityLabel = "Velocidad de reproducción"
        speedButton.translatesAutoresizingMaskIntoConstraints = false
        speedWidth.isActive = true

        elapsedLabel.accessibilityIdentifier = "reader.audio.elapsed"
        remainingLabel.accessibilityIdentifier = "reader.audio.remaining"
        elapsedWidth.isActive = true
        remainingLabel.isHidden = true
        remainingWidth.isActive = false

        skipBackButton.setImage(UIImage(systemName: "gobackward.15"), for: .normal)
        skipBackButton.accessibilityLabel = "Retroceder 15 segundos"
        skipBackButton.translatesAutoresizingMaskIntoConstraints = false

        playPauseButton.tintColor = MargenTheme.Companion.ink
        playPauseButton.accessibilityLabel = "Pausar"
        playPauseButton.translatesAutoresizingMaskIntoConstraints = false
        playWidth.isActive = true
        playHeight.isActive = true

        skipForwardButton.setImage(UIImage(systemName: "goforward.15"), for: .normal)
        skipForwardButton.accessibilityLabel = "Avanzar 15 segundos"
        skipForwardButton.translatesAutoresizingMaskIntoConstraints = false

        stopButton.setImage(UIImage(systemName: "xmark"), for: .normal)
        stopButton.accessibilityLabel = "Detener"
        stopButton.translatesAutoresizingMaskIntoConstraints = false

        let transportButtons: [UIButton] = [skipBackButton, skipForwardButton, stopButton]
        for button in transportButtons {
            button.tintColor = MargenTheme.Companion.transportDetail
        }
        MargenTheme.TabContent.style(statusLabel, as: .caption1, weight: .bold)
        statusLabel.textColor = MargenTheme.Companion.transportText
        statusLabel.accessibilityIdentifier = "reader.audio.status"
        statusLabel.lineBreakMode = .byWordWrapping
        statusLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let timeLabels: [UILabel] = [elapsedLabel, remainingLabel]
        for label in timeLabels {
            label.font = MargenTheme.TabContent.font(.caption1, weight: .regular)
            label.textColor = MargenTheme.Companion.transportDetail
            label.adjustsFontForContentSizeCategory = true
            label.translatesAutoresizingMaskIntoConstraints = false
        }
        timeline.alignment = .center
        timeline.spacing = 8
        metadata.axis = .vertical
        metadata.spacing = 2
        transport.alignment = .center
        transport.distribution = .equalSpacing
        transport.spacing = 4
        details.alignment = .center
        details.spacing = 8
        speedRow.alignment = .center
        speedRow.isHidden = true
        stack.axis = .vertical
        stack.isLayoutMarginsRelativeArrangement = true
        stack.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 3, leading: 14, bottom: 8, trailing: 14)
        MargenTheme.Interface.card(stack, fill: MargenTheme.Companion.transport, radius: 20)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (player: ReaderPlayerBarView, _) in
            player.setNeedsLayout()
        }

        playPauseButton.layer.cornerRadius = 24
        playPauseButton.layer.masksToBounds = true

        skipBackButton.addAction(UIAction { [weak self] _ in self?.state?.onSkipBack() }, for: .primaryActionTriggered)
        playPauseButton.addAction(UIAction { [weak self] _ in self?.state?.onPlayPause() }, for: .primaryActionTriggered)
        skipForwardButton.addAction(UIAction { [weak self] _ in self?.state?.onSkipForward() }, for: .primaryActionTriggered)
        stopButton.addAction(UIAction { [weak self] _ in self?.state?.onStop() }, for: .primaryActionTriggered)
    }

    override func layoutSubviews() {
        guard stack != nil else { super.layoutSubviews(); return }
        let width = safeAreaLayoutGuide.layoutFrame.width
        if width > 0 { updateMetadataLayout(width: width) }
        super.layoutSubviews()
    }

    func useFolioTransport() {
        isFolioTransport = true
        playWidth.constant = playDiameter
        playHeight.constant = playDiameter
        playPauseButton.layer.cornerRadius = playDiameter / 2
        stopButton.setImage(UIImage(systemName: "stop.fill"), for: .normal)
        let style = MargenTheme.Companion.self
        MargenTheme.Interface.card(stack, fill: style.inset, radius: 18)
        statusLabel.textColor = style.text
        elapsedLabel.textColor = style.muted
        remainingLabel.textColor = style.muted
        let transportButtons: [UIButton] = [skipBackButton, skipForwardButton, stopButton]
        for button in transportButtons { button.tintColor = style.text }
    }

    private func updateMetadataLayout(width: CGFloat) {
        let accessible = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        let outer: CGFloat = accessible ? 6 : 16
        let inner: CGFloat = accessible ? 4 : 14
        if cardLeading.constant != outer {
            cardLeading.constant = outer
            cardTrailing.constant = -outer
            stack.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 3, leading: inner, bottom: 8, trailing: inner)
        }
        let available = max(0, width - 2 * (outer + inner))
        let speed = max(44, ceil(speedButton.intrinsicContentSize.width))
        let elapsed = timeWidth(elapsedLabel)
        let remaining = timeWidth(remainingLabel)
        let showsRemaining = remaining > 0
        if elapsedWidth.constant != elapsed { elapsedWidth.constant = elapsed }
        if remainingWidth.constant != remaining { remainingWidth.constant = remaining }
        if remainingWidth.isActive != showsRemaining { remainingWidth.isActive = showsRemaining }
        if speedWidth.constant != speed { speedWidth.constant = speed }

        let clocks = elapsed + (remaining > 0 ? timeline.spacing + remaining : 0)
        let transportWidths: CGFloat = (state?.supportsSeeking == false ? 0 : 88) + playDiameter + 44
        // Fixed, adjacent touch targets allow the transport to use the whole
        // row at accessibility sizes. At regular sizes keep the visible gap.
        let controlsGap: CGFloat = accessible ? 0 : 4
        if transport.spacing != controlsGap { transport.spacing = controlsGap }
        let stopWidth: CGFloat = 44

        // Keep the speed button at its measured width. If the clocks need the
        // whole row, move speed beside transport. The stop button can share
        // the time row so the largest text still leaves room for reading.
        let speedStack: UIStackView
        var stopByClocks = false
        var stackClocks = false
        if isFolioTransport && transportWidths + 4 * controlsGap + speed <= available && clocks <= available {
            speedStack = transport
        } else if clocks + details.spacing + speed <= available {
            speedStack = details
        } else if clocks <= available && transportWidths + 4 * controlsGap + speed <= available {
            speedStack = transport
        } else if clocks + timeline.spacing + stopWidth <= available
                    && transportWidths - stopWidth + 3 * controlsGap + speed <= available {
            speedStack = transport
            stopByClocks = true
        } else if clocks > available && max(elapsed, remaining) + details.spacing + speed <= available {
            speedStack = details
            stackClocks = true
        } else {
            speedStack = speedRow
            stackClocks = clocks > available
        }

        let metadataWidth = speedStack === details ? available - details.spacing - speed : available
        let statusWidth = statusLabel.sizeThatFits(CGSize(
            width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude
        )).width
        let statusStack: UIStackView = accessible || statusWidth > metadataWidth ? stack : metadata
        arrange(statusLabel, in: statusStack, at: 0)
        arrange(stopButton, in: stopByClocks ? timeline : transport, at: stopByClocks ? 2 : 3)
        if speedButton.superview !== speedStack {
            speedButton.removeFromSuperview()
            if isFolioTransport && speedStack === transport {
                speedStack.insertArrangedSubview(speedButton, at: 0)
            } else {
                speedStack.addArrangedSubview(speedButton)
            }
        }
        let hideExtraSpeedRow = speedStack !== speedRow
        if speedRow.isHidden != hideExtraSpeedRow { speedRow.isHidden = hideExtraSpeedRow }
        let axis: NSLayoutConstraint.Axis = stackClocks ? .vertical : .horizontal
        if timeline.axis != axis {
            timeline.axis = axis
            timeline.alignment = stackClocks ? .leading : .center
        }
    }

    private func timeWidth(_ label: UILabel) -> CGFloat {
        guard let text = label.text, let font = label.font else { return 0 }
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }

    private func arrange(_ view: UIView, in destination: UIStackView, at index: Int) {
        guard view.superview !== destination else { return }
        view.removeFromSuperview()
        destination.insertArrangedSubview(view, at: index)
    }

    func configure(_ state: ReaderBottomBarState.PlayerState) {
        self.state = state

        speedButton.removeTarget(nil, action: nil, for: .primaryActionTriggered)
        speedButton.setTitle(speedLabel(state.speed), for: .normal)
        speedButton.setTitleColor(isFolioTransport ? MargenTheme.Companion.text : MargenTheme.Companion.marker, for: .normal)
        let children = state.speedOptions.map { value -> UIAction in
            UIAction(title: speedLabel(value), state: value == state.speed ? .on : .off) { [weak self] _ in
                self?.state?.onSpeed(value)
            }
        }
        speedButton.menu = UIMenu(children: children)

        let status = state.statusTitle
        let changed = statusLabel.text != nil && statusLabel.text != status
        statusLabel.text = status
        statusLabel.accessibilityLabel = [status, state.sourceLabel].compactMap { $0 }.joined(separator: ". ")
        if changed, statusLabel.window != nil, !UIAccessibility.isReduceMotionEnabled {
            statusLabel.alpha = 0.62
            UIView.animate(withDuration: 0.14, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.statusLabel.alpha = 1
            }
        }
        skipBackButton.isEnabled = state.canSkipBack && !state.isFinished
        skipForwardButton.isEnabled = state.canSkipForward && !state.isFinished
        skipBackButton.isHidden = !state.supportsSeeking
        skipForwardButton.isHidden = !state.supportsSeeking
        playPauseButton.isEnabled = !state.isLoading
        playPauseButton.backgroundColor = state.isLoading
            ? MargenTheme.Companion.marker.withAlphaComponent(0.5) : MargenTheme.Companion.marker
        updatePlayback(elapsed: state.elapsed, remaining: state.remaining)
        playPauseButton.setImage(UIImage(systemName: state.primaryActionSymbol), for: .normal)
        playPauseButton.accessibilityLabel = state.primaryActionTitle
        setNeedsLayout()
    }

    func updatePlayback(elapsed: TimeInterval, remaining: TimeInterval?) {
        let elapsedText = timeLabel(elapsed)
        let remainingText = remaining.map { "-" + timeLabel($0) }
        guard elapsedLabel.text != elapsedText || remainingLabel.text != remainingText else { return }
        elapsedLabel.text = elapsedText
        remainingLabel.text = remainingText
        if remaining == nil { remainingWidth.isActive = false }
        remainingLabel.isHidden = remaining == nil
        setNeedsLayout()
    }

    private func speedLabel(_ value: Double) -> String {
        switch value {
        case 0.75: "0,75×"
        case 1.25: "1,25×"
        case 1.5: "1,5×"
        default: "1×"
        }
    }

    private func timeLabel(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval.rounded()))
        return "\(total / 60):\(String(format: "%02d", total % 60))"
    }
}

/// The selected block's actions while reading in pages: they sit with the
/// page indicator instead of pushing text out of the fixed page.
final class ReaderSelectedActionsRow: UIView {
    @IBOutlet private var snippetLabel: UILabel!
    @IBOutlet private var listenButton: UIButton!
    @IBOutlet var understandButton: UIButton!
    @IBOutlet private var buttonsStack: UIStackView!
    @IBOutlet private var stack: UIStackView!
    private var actions: SelectedBlockActions?

    override init(frame: CGRect) {
        super.init(frame: frame)
        loadReaderComponentNib("ReaderSelectedActionsRow", into: self)
        configureLoadedViews()
    }
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        loadReaderComponentNib("ReaderSelectedActionsRow", into: self)
        configureLoadedViews()
    }

    private func configureLoadedViews() {
        snippetLabel.font = MargenTheme.TabContent.font(.caption1); snippetLabel.textColor = .secondaryLabel
        snippetLabel.numberOfLines = 1; snippetLabel.adjustsFontForContentSizeCategory = true
        snippetLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        snippetLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        listenButton.configuration = MargenTheme.Interface.action("Escuchar", symbol: "speaker.wave.2", fill: MargenTheme.Companion.inset, foreground: MargenTheme.Companion.text)
        listenButton.accessibilityLabel = "Escuchar este fragmento"; listenButton.accessibilityHint = "Elige la voz del iPhone o Deepgram"
        understandButton.configuration = MargenTheme.Interface.action("Entender", symbol: "text.bubble", fill: MargenTheme.Companion.selection, foreground: MargenTheme.Companion.text)
        understandButton.accessibilityLabel = "Entender este fragmento"
        stack.isLayoutMarginsRelativeArrangement = true
        stack.layoutMargins = UIEdgeInsets(top: 6, left: 16, bottom: 6, right: 16)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (row: ReaderSelectedActionsRow, _) in
            let stacked = row.traitCollection.preferredContentSizeCategory.isAccessibilityCategory
            row.buttonsStack.axis = stacked ? .vertical : .horizontal; row.buttonsStack.distribution = stacked ? .fill : .fillEqually
        }
        listenButton.menu = UIMenu(children: [
            UIAction(title: "Voz del iPhone", image: UIImage(systemName: "speaker.wave.2")) { [weak self] _ in self?.actions?.onListenDevice() },
            UIAction(title: "Deepgram (nube)", image: UIImage(systemName: "waveform")) { [weak self] _ in self?.actions?.onListenCloud() },
        ])
        listenButton.showsMenuAsPrimaryAction = true
        understandButton.addAction(UIAction { [weak self] _ in self?.actions?.onUnderstand() }, for: .primaryActionTriggered)
    }

    func configure(_ actions: SelectedBlockActions) {
        self.actions = actions
        snippetLabel.text = actions.title

        // The reader's last chosen voice sits first, with a checkmark.
        let device = UIAction(
            title: "Voz del iPhone",
            image: UIImage(systemName: "speaker.wave.2"),
            state: actions.preferredVoice == "device" ? .on : .off
        ) { [weak self] _ in
            self?.actions?.onListenDevice()
        }
        let cloud = UIAction(
            title: "Deepgram (nube)",
            image: UIImage(systemName: "waveform"),
            state: actions.preferredVoice == "cloud" ? .on : .off
        ) { [weak self] _ in
            self?.actions?.onListenCloud()
        }
        listenButton.menu = UIMenu(children: actions.preferredVoice == "cloud" ? [cloud, device] : [device, cloud])
        listenButton.showsMenuAsPrimaryAction = true
    }
}

/// Section cue and page position for the paginated mode.
final class ReaderPageIndicatorView: UIView {
    @IBOutlet private var cueIcon: UIImageView!
    @IBOutlet private var stack: UIStackView!
    @IBOutlet private var cueRow: UIStackView!
    @IBOutlet private var cueLabel: UILabel!
    @IBOutlet private var pageLabel: UILabel!

    override init(frame: CGRect) {
        super.init(frame: frame)
        loadReaderComponentNib("ReaderPageIndicatorView", into: self)
        configureLoadedViews()
    }
    required init?(coder: NSCoder) {
        super.init(coder: coder)
        loadReaderComponentNib("ReaderPageIndicatorView", into: self)
        configureLoadedViews()
    }
    private func configureLoadedViews() {
        cueIcon.contentMode = .center; cueIcon.tintColor = UIColor.secondaryLabel; cueIcon.accessibilityElementsHidden = true
        cueLabel.numberOfLines = 2; cueLabel.font = MargenTheme.TabContent.font(.caption1); cueLabel.textColor = UIColor.secondaryLabel; cueLabel.adjustsFontForContentSizeCategory = true
        pageLabel.numberOfLines = 0; pageLabel.font = MargenTheme.TabContent.font(.caption1, weight: .semibold); pageLabel.textColor = UIColor.label; pageLabel.adjustsFontForContentSizeCategory = true; pageLabel.textAlignment = .natural
        pageLabel.setContentHuggingPriority(.required, for: .horizontal); pageLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        cueLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        stack.isLayoutMarginsRelativeArrangement = true
        stack.layoutMargins = UIEdgeInsets(top: 8, left: 16, bottom: 8, right: 16)
        updateArrangement()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        updateArrangement()
    }

    private func updateArrangement() {
        guard let stack, let pageLabel else { return }
        let accessibilitySize = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        stack.axis = accessibilitySize ? .vertical : .horizontal
        stack.alignment = accessibilitySize ? .fill : .center
        pageLabel.setContentHuggingPriority(accessibilitySize ? .defaultHigh : .required, for: .horizontal)
        pageLabel.setContentCompressionResistancePriority(accessibilitySize ? .defaultHigh : .required, for: .horizontal)
    }

    func configure(cue: (label: String, isPDF: Bool)?, pageNumber: String?) {
        cueRow.isHidden = cue == nil
        if let cue {
            cueIcon.image = UIImage(systemName: cue.isPDF ? "doc.text" : "text.book.closed")
            cueLabel.text = cue.label
        }
        pageLabel.text = pageNumber
        pageLabel.isHidden = pageNumber == nil
        isAccessibilityElement = cue != nil || pageNumber != nil
        accessibilityLabel = [cue?.label, pageNumber].compactMap { $0 }.joined(separator: ". ")
    }
}
