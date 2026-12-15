import Combine
import CoreData
import UIKit
import os

/// UIKit app lifecycle entry point. The scene owns the single window; the
/// shared persistence, importer, and API client live for the whole session
/// and are handed to the root container.
@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool { true }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    private let persistence = Persistence()
    private let importer = ImportCoordinator()
    private let auth = SupabaseAuthController()
    private let client = ReaderAPI(identityToken: {
        await AccountSession.currentAccessToken()
    })
    private lazy var analytics = AnalyticsService(auth: auth)
    private let audioPreparation = BookAudioPreparation()
    private lazy var defaultLibrary = DefaultLibraryImporter(importer: importer)

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else {
            return
        }
        // One open per day feeds the reading streak shown on Inicio.
        ReadingStreak.shared.recordOpen()

        // The account session is optional. Provider requests keep working
        // without it and their spend is recorded as unassociated.
        let auth = self.auth
        AccountSession.accessTokenProvider = { await auth.validAccessToken() }
        analytics.start()
        importer.analytics = analytics
        Task { await auth.restore() }

        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = RootContainerViewController(
            persistence: persistence,
            importer: importer,
            client: client,
            defaultLibrary: defaultLibrary,
            auth: auth,
            analytics: analytics
        )
        AppServices.importer = importer
        AppServices.audioPreparation = audioPreparation
        window.makeKeyAndVisible()
        self.window = window
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        analytics.recordAppActive()
        analytics.scheduleFlush(after: 0.5)
    }
}

/// Owns the tab root once the store is open and the launch transition.
final class RootContainerViewController: UIViewController {
    private let persistence: Persistence
    private let importer: ImportCoordinator
    private let client: ReaderAPI
    private let defaultLibrary: DefaultLibraryImporter
    private let auth: SupabaseAuthController
    private let analytics: AnalyticsService

    private static let launchTiming = OSLog(subsystem: "Margen", category: .pointsOfInterest)
    private var launchTrace: OSSignpostID?
    private var tabController: MargenTabBarController?
    private var launchOverlay: LaunchOverlayView?
    private var cancellables: Set<AnyCancellable> = []

    init(
        persistence: Persistence,
        importer: ImportCoordinator,
        client: ReaderAPI,
        defaultLibrary: DefaultLibraryImporter,
        auth: SupabaseAuthController,
        analytics: AnalyticsService
    ) {
        self.persistence = persistence
        self.importer = importer
        self.client = client
        self.defaultLibrary = defaultLibrary
        self.auth = auth
        self.analytics = analytics
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("Programmatic UI only") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let trace = OSSignpostID(log: Self.launchTiming)
        launchTrace = trace
        os_signpost(.begin, log: Self.launchTiming, name: "Root to tabs ready", signpostID: trace)

        persistence.$context
            .receive(on: DispatchQueue.main)
            .sink { [weak self] context in
                guard let self else { return }
                if let context, self.tabController == nil {
                    self.installTabs(context: context)
                    // The tabs go up first; the bundled examples then import
                    // one at a time through the normal pipeline. Biblioteca
                    // observes the gradual Core Data saves, so Inicio and the
                    // library never wait for the whole batch. Recovery of
                    // interrupted imports already ran inside Persistence. The
                    // unit-test host also reaches this point, so the pass
                    // stays a product behavior and never auto-imports into
                    // the host app's own store.
                    if DefaultLibraryImporter.shouldRunAutomatically {
                        Task { [defaultLibrary] in
                            let trace = OSSignpostID(log: Self.launchTiming)
                            os_signpost(.begin, log: Self.launchTiming, name: "Bundled library import", signpostID: trace)
                            await defaultLibrary.importPendingSeeds(context: context)
                            os_signpost(.end, log: Self.launchTiming, name: "Bundled library import", signpostID: trace)
                        }
                    }
                }
            }
            .store(in: &cancellables)

        persistence.$error
            .receive(on: DispatchQueue.main)
            .sink { [weak self] error in
                guard let self, let error else { return }
                self.showUnavailable(message: error.localizedDescription)
            }
            .store(in: &cancellables)

        // Whole-book audio: only a document whose import finished after the
        // reader opted in at import time starts its preparation queue, once.
        // Declined or interrupted imports never start it here.
        importer.$job
            .receive(on: DispatchQueue.main)
            .sink { [weak self] job in
                guard let self else { return }
                guard let job, job.state == .ready, job.wantsBookAudio,
                      let documentID = job.documentID
                else { return }
                guard !self.audioStartedFor.contains(documentID) else { return }
                self.audioStartedFor.insert(documentID)
                if let context = self.persistence.context,
                   let preparation = AppServices.audioPreparation {
                    preparation.beginPreparation(documentID: documentID, context: context, client: self.client)
                }
            }
            .store(in: &cancellables)

        presentLaunchOverlay()
    }

    /// Documents whose opted-in import already started audio preparation.
    private var audioStartedFor: Set<UUID> = []

    // MARK: - States

    private func showUnavailable(message: String) {
        guard tabController == nil else { return }
        finishLaunchTrace()
        launchOverlay?.removeFromSuperview()
        launchOverlay = nil
        view.subviews.forEach { $0.removeFromSuperview() }

        let icon = UIImageView(image: UIImage(systemName: "externaldrive.badge.exclamationmark"))
        icon.tintColor = .secondaryLabel
        icon.contentMode = .center
        icon.accessibilityElementsHidden = true
        let title = UILabel()
        title.text = "No se pudo abrir la biblioteca"
        title.font = MargenTheme.sans(.title3, weight: .semibold)
        title.textAlignment = .center
        title.adjustsFontForContentSizeCategory = true
        let detail = UILabel()
        detail.text = message
        detail.font = MargenTheme.sans(.subheadline)
        detail.textColor = .secondaryLabel
        detail.textAlignment = .center
        detail.numberOfLines = 0
        detail.adjustsFontForContentSizeCategory = true

        let stack = UIStackView(arrangedSubviews: [icon, title, detail])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = MargenTheme.Spacing.m
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            icon.heightAnchor.constraint(equalToConstant: 44),
            stack.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: MargenTheme.Spacing.xl),
            stack.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -MargenTheme.Spacing.xl),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }

    private func installTabs(context: NSManagedObjectContext) {
        AppServices.context = context
        AppServices.importer = importer

        let dependencies = MainStoryboardDependencies(
            context: context,
            importer: importer,
            client: client,
            auth: auth,
            analytics: analytics,
            selectTab: { [weak self] in self?.selectTab($0) },
            openReader: { [weak self] in self?.openReader($0, on: $1) },
            openAccount: { [weak self] in self?.tabController?.openAccount() },
            importDocument: { [weak self] in
                guard let self else { return }
                self.selectTab(.biblioteca)
                let navigation = self.tabController?.selectedViewController as? UINavigationController
                (navigation?.topViewController as? LibraryViewController)?.chooseFile()
            },
            openRepaso: { [weak self] in self?.pushRepasoRoute($0) },
            openCitation: { [weak self] in self?.openReaderFromRepaso(documentID: $0, paragraphID: $1) }
        )
        dependencies.decode {
            guard let tabs = UIStoryboard(name: "Main", bundle: nil)
                    .instantiateInitialViewController() as? MargenTabBarController,
                  let stacks = tabs.viewControllers as? [UINavigationController],
                  stacks.count == AppTab.allCases.count else {
                showUnavailable(message: "No se pudo abrir la navegación de Margen.")
                return
            }
            tabs.storyboardDependencies = dependencies
            tabs.selectedIndex = AppTab.inicio.index
            for (tab, navigation) in zip(AppTab.allCases, stacks) {
                navigation.tabBarItem = tab.makeTabBarItem()
                if tab != .repaso {
                    navigation.delegate = self
                    navigation.setNavigationBarHidden(true, animated: false)
                }
            }
            addChild(tabs)
            view.addSubview(tabs.view)
            tabs.view.frame = view.bounds
            tabs.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            tabs.didMove(toParent: self)
            tabController = tabs
            finishLaunchTrace()
            dismissLaunch()
        }
    }

    // MARK: - Cross-tab navigation

    func selectTab(_ tab: AppTab) {
        tabController?.selectedIndex = tab.index
    }

    /// Push on the originating tab so UIKit Back restores that same stack.
    private func openReader(_ documentID: UUID, on tab: AppTab) {
        guard AppServices.importer?.isRemovingDocument(documentID) != true else { return }
        selectTab(tab)
        guard let navigation = tabController?.viewControllers?[tab.index] as? UINavigationController else { return }
        let reader = ReaderViewController(documentID: documentID, client: client, analytics: analytics)
        reader.hidesBottomBarWhenPushed = true
        navigation.pushViewController(reader, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    private func openReaderFromRepaso(documentID: UUID, paragraphID: UUID?) {
        guard AppServices.importer?.isRemovingDocument(documentID) != true else { return }
        selectTab(.repaso)
        guard let navigation = tabController?.viewControllers?[AppTab.repaso.index] as? UINavigationController else { return }
        let reader = ReaderViewController(
            documentID: documentID,
            initialParagraphID: paragraphID,
            client: client,
            showsRepasoShortcut: false,
            analytics: analytics
        )
        reader.hidesBottomBarWhenPushed = true
        navigation.pushViewController(reader, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    /// Routes inside the **Repaso** tab: the quiz sits above the chooser and a
    /// citation reader above the quiz, so Back restores the same result.
    private func pushRepasoRoute(_ route: RepasoRoute) {
        selectTab(.repaso)
        guard let navigation = tabController?.viewControllers?[AppTab.repaso.index] as? UINavigationController,
              let context = persistence.context
        else { return }
        switch route {
        case let .repaso(documentID, currentParagraphID, initialSessionID):
            let repaso = RepasoViewController(
                context: context,
                documentID: documentID,
                client: client,
                currentParagraphID: currentParagraphID,
                initialSessionID: initialSessionID,
                showsCloseButton: false,
                usesCompanionResults: true,
                analytics: analytics,
                onOpenCitation: { [weak self] paragraphID in
                    self?.pushRepasoRoute(RepasoRouting.citationRoute(
                        documentID: documentID,
                        sourceParagraphID: paragraphID
                    ))
                }
            )
            navigation.pushViewController(repaso, animated: true)
        case let .reader(documentID, paragraphID):
            openReaderFromRepaso(documentID: documentID, paragraphID: paragraphID)
        }
    }

    // MARK: - Launch transition

    private func finishLaunchTrace() {
        guard let trace = launchTrace else { return }
        launchTrace = nil
        os_signpost(.end, log: Self.launchTiming, name: "Root to tabs ready", signpostID: trace)
    }

    private func presentLaunchOverlay() {
        let overlay = LaunchOverlayView(frame: view.bounds)
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(overlay)
        launchOverlay = overlay
    }

    private func dismissLaunch() {
        guard let overlay = launchOverlay else { return }
        launchOverlay = nil
        view.bringSubviewToFront(overlay)
        overlay.accessibilityElementsHidden = true
        if !MargenMotion.permitsAnimation(in: overlay) {
            overlay.removeFromSuperview()
        } else {
            UIView.animate(withDuration: MargenMotion.confirmation, delay: 0, options: [.allowUserInteraction]) {
                overlay.alpha = 0
            } completion: { _ in overlay.removeFromSuperview() }
        }
    }
}

extension RootContainerViewController: UINavigationControllerDelegate {
    func navigationController(
        _ navigationController: UINavigationController,
        willShow viewController: UIViewController,
        animated: Bool
    ) {
        let isRoot = viewController === navigationController.viewControllers.first
        navigationController.setNavigationBarHidden(isRoot, animated: animated)
    }
}

/// UIKit decodes relationship destinations with init(coder:). Only the
/// synchronous Main load and its Cuenta presentation install these shared
/// dependencies. The destinations use designated initializers to preserve
/// the instance UIKit allocated for each scene.
@MainActor
struct MainStoryboardDependencies {
    private(set) static var decoding: MainStoryboardDependencies?

    let context: NSManagedObjectContext
    let importer: ImportCoordinator
    let client: ReaderAPI
    let auth: SupabaseAuthController
    let analytics: AnalyticsService
    let selectTab: (AppTab) -> Void
    let openReader: (UUID, AppTab) -> Void
    let openAccount: () -> Void
    let importDocument: () -> Void
    let openRepaso: (RepasoRoute) -> Void
    let openCitation: (UUID, UUID?) -> Void

    func decode<T>(_ body: () -> T) -> T {
        let previous = Self.decoding
        Self.decoding = self
        defer { Self.decoding = previous }
        return body()
    }
}

final class MargenTabBarController: UITabBarController, UITabBarControllerDelegate {
    fileprivate var storyboardDependencies: MainStoryboardDependencies?

    func openAccount() {
        guard let storyboardDependencies, presentedViewController == nil else { return }
        storyboardDependencies.decode {
            performSegue(withIdentifier: "MostrarCuenta", sender: nil)
        }
    }

    private typealias Theme = MargenTheme.TabContent
    private let capsule = UIVisualEffectView(effect: nil)
    private let selection = UIView()
    private lazy var transparentSelectionIndicator = UIGraphicsImageRenderer(
        size: CGSize(width: 1, height: 1)
    ).image { _ in }.withRenderingMode(.alwaysOriginal)
    private var itemCenterSpacing: CGFloat = 0
    private var reservedOverlap: CGFloat = 0

    private var usesCompatibilityCapsule: Bool {
        if #available(iOS 26.0, *) { return false }
        return true
    }

    // Used by the geometry tests and by the system reduce-transparency change.
    func updateCapsuleMaterial(reduceTransparency: Bool? = nil) {
        guard usesCompatibilityCapsule else { return }
        let increasedContrast = traitCollection.accessibilityContrast == .high
        let prefersOpaque = reduceTransparency ?? UIAccessibility.isReduceTransparencyEnabled
        let opaque = increasedContrast || prefersOpaque
        capsule.effect = opaque ? nil : UIBlurEffect(style: .systemMaterial)
        capsule.contentView.backgroundColor = MargenTheme.Companion.tabMaterial.withAlphaComponent(opaque ? 1 : 0.60)
        let stroke = increasedContrast
            ? MargenTheme.Companion.text.withAlphaComponent(0.46)
            : MargenTheme.Companion.rule
        capsule.layer.borderColor = stroke.resolvedColor(with: traitCollection).cgColor
        selection.layer.borderWidth = increasedContrast ? 1 : 0
        selection.layer.borderColor = increasedContrast
            ? MargenTheme.Companion.text.resolvedColor(with: traitCollection).cgColor
            : nil
    }

    override var selectedIndex: Int {
        didSet {
            if isViewLoaded { layoutCapsule() }
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        delegate = self
        // UIKit owns the material, vibrancy, selection and safe area on iOS 26.
        tabBar.tintColor = MargenTheme.Companion.navigationAccent
        guard usesCompatibilityCapsule else { return }
        tabBar.clipsToBounds = false

        capsule.accessibilityIdentifier = "Margen.TabCapsule"
        capsule.isUserInteractionEnabled = false
        capsule.accessibilityElementsHidden = true
        capsule.layer.cornerCurve = .continuous
        capsule.layer.borderWidth = 1 / max(traitCollection.displayScale, 1)
        capsule.clipsToBounds = true
        selection.backgroundColor = MargenTheme.Companion.tabSelection
        selection.accessibilityIdentifier = "Margen.TabSelection"
        selection.layer.cornerCurve = .continuous
        capsule.contentView.addSubview(selection)
        // Decoration travels with the native tab bar. All hits and navigation
        // are handled by UIKit's original three UITabBarItems.
        tabBar.insertSubview(capsule, at: 0)

        NotificationCenter.default.addObserver(
            self, selector: #selector(transparencyChanged),
            name: UIAccessibility.reduceTransparencyStatusDidChangeNotification, object: nil
        )
        updateCapsuleMaterial()
        configureAppearance()
    }

    @objc private func transparencyChanged() {
        updateCapsuleMaterial()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        guard isViewLoaded, usesCompatibilityCapsule else { return }
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle
            || previousTraitCollection?.accessibilityContrast != traitCollection.accessibilityContrast {
            updateCapsuleMaterial()
        }
        if previousTraitCollection?.preferredContentSizeCategory != traitCollection.preferredContentSizeCategory
            || previousTraitCollection?.accessibilityContrast != traitCollection.accessibilityContrast {
            configureAppearance()
        }
    }

    private func configureAppearance() {
        let appearance = UITabBarAppearance()
        appearance.configureWithTransparentBackground()
        appearance.shadowColor = .clear
        // An absent image lets UIKit provide its default selection background.
        appearance.selectionIndicatorImage = transparentSelectionIndicator
        appearance.selectionIndicatorTintColor = .clear
        // UIKit treats zero as automatic spacing. Subtract one pixel from the
        // slot width so the native items still share the capsule's exact pitch.
        let itemSpacing = 1 / max(tabBar.traitCollection.displayScale, 1)
        let itemWidth = max(0, itemCenterSpacing - itemSpacing)
        appearance.stackedItemPositioning = .centered
        appearance.stackedItemWidth = itemWidth
        appearance.stackedItemSpacing = itemSpacing
        tabBar.itemPositioning = .centered
        tabBar.itemWidth = itemWidth
        tabBar.itemSpacing = itemSpacing
        let metrics = UIFontMetrics(forTextStyle: .caption2)
        let unselectedColor = traitCollection.accessibilityContrast == .high
            ? MargenTheme.Companion.text
            : MargenTheme.Companion.muted
        for layout in [appearance.stackedLayoutAppearance, appearance.inlineLayoutAppearance, appearance.compactInlineLayoutAppearance] {
            layout.normal.iconColor = unselectedColor
            layout.normal.titleTextAttributes = [
                .foregroundColor: unselectedColor,
                .font: metrics.scaledFont(for: Theme.unscaledFont(11, weight: .medium),
                                          maximumPointSize: 15, compatibleWith: traitCollection),
            ]
            layout.selected.iconColor = MargenTheme.Companion.navigationAccent
            layout.selected.titleTextAttributes = [
                .foregroundColor: MargenTheme.Companion.text,
                .font: metrics.scaledFont(for: Theme.unscaledFont(11, weight: .bold),
                                          maximumPointSize: 15, compatibleWith: traitCollection),
            ]
        }
        tabBar.standardAppearance = appearance
        tabBar.scrollEdgeAppearance = appearance
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        layoutCapsule()
    }

    func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
        layoutCapsule(animateSelection: !UIAccessibility.isReduceMotionEnabled)
    }

    private func layoutCapsule(animateSelection: Bool = false) {
        guard usesCompatibilityCapsule else { return }
        let safe = tabBar.safeAreaInsets
        let usableWidth = tabBar.bounds.width - safe.left - safe.right
        let itemHeight = tabBar.bounds.height - safe.bottom
        guard let items = tabBar.items, items.count == 3, usableWidth >= 150, itemHeight > 0 else {
            capsule.isHidden = true
            return
        }

        let height: CGFloat = traitCollection.verticalSizeClass == .compact ? 50 : 60
        let width = min(floor(usableWidth * 0.88), 484)
        let padding: CGFloat = 4
        let step = (width - 2 * padding) / CGFloat(items.count)
        if abs(itemCenterSpacing - step) > 0.5 {
            itemCenterSpacing = step
            configureAppearance()
        }
        capsule.isHidden = false
        capsule.frame = CGRect(
            x: safe.left + (usableWidth - width) / 2,
            y: itemHeight - height,
            width: width,
            height: height
        )
        capsule.layer.cornerRadius = height / 2
        reserveRootContentSpace(max(0, height - itemHeight))

        guard items.indices.contains(selectedIndex) else {
            selection.isHidden = true
            return
        }
        let slot = tabBar.effectiveUserInterfaceLayoutDirection == .rightToLeft
            ? items.count - 1 - selectedIndex : selectedIndex
        let selectionFrame = CGRect(
            x: padding + CGFloat(slot) * step + 2, y: padding,
            width: step - 4, height: height - 2 * padding
        )
        selection.isHidden = false
        selection.layer.cornerRadius = selectionFrame.height / 2
        guard selectionFrame != selection.frame else { return }
        if animateSelection, view.window != nil {
            UIView.animate(withDuration: 0.20, delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
                self.selection.frame = selectionFrame
            }
        } else {
            selection.frame = selectionFrame
        }
    }

    private func reserveRootContentSpace(_ overlap: CGFloat) {
        let delta = overlap - reservedOverlap
        guard abs(delta) > 0.5 else { return }
        reservedOverlap = overlap
        for case let navigation as UINavigationController in viewControllers ?? [] {
            guard let root = navigation.viewControllers.first else { continue }
            var insets = root.additionalSafeAreaInsets
            insets.bottom += delta
            root.additionalSafeAreaInsets = insets
        }
    }
}

extension AppTab {
    var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    @MainActor
    func makeTabBarItem() -> UITabBarItem {
        let item = UITabBarItem(
            title: title,
            image: MargenSignature.image(for: self, selected: false),
            selectedImage: MargenSignature.image(for: self, selected: true)
        )
        item.tag = index
        if #unavailable(iOS 26.0) {
            item.imageInsets = UIEdgeInsets(top: -2, left: 0, bottom: 2, right: 0)
        }
        return item
    }
}
