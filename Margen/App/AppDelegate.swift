import Combine
import CoreData
import UIKit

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

/// Owns the tab root once the store is open, the launch transition, and the
/// merge of background-context saves into the view context.
final class RootContainerViewController: UIViewController {
    private let persistence: Persistence
    private let importer: ImportCoordinator
    private let client: ReaderAPI
    private let defaultLibrary: DefaultLibraryImporter
    private let auth: SupabaseAuthController
    private let analytics: AnalyticsService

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
                            await defaultLibrary.importPendingSeeds(context: context)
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

        NotificationCenter.default
            .publisher(for: .NSManagedObjectContextDidSave)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                guard let self,
                      let saved = notification.object as? NSManagedObjectContext,
                      let context = self.persistence.context,
                      saved !== context
                else { return }
                context.mergeChanges(fromContextDidSave: notification)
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

        showOpening()
        scheduleLaunchDismiss()
    }

    /// Documents whose opted-in import already started audio preparation.
    private var audioStartedFor: Set<UUID> = []

    // MARK: - States

    private func showOpening() {
        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.startAnimating()
        let label = UILabel()
        label.text = "Abriendo biblioteca…"
        label.font = MargenTheme.sans(.subheadline)
        label.textColor = .secondaryLabel
        label.adjustsFontForContentSizeCategory = true

        let stack = UIStackView(arrangedSubviews: [spinner, label])
        stack.axis = .horizontal
        stack.spacing = MargenTheme.Spacing.s
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
    }

    private func showUnavailable(message: String) {
        guard tabController == nil else { return }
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
        view.subviews.forEach { $0.removeFromSuperview() }
        AppServices.context = context
        AppServices.importer = importer

        let home = UINavigationController(rootViewController: HomeViewController(
            context: context,
            importer: importer,
            streak: ReadingStreak.shared,
            onOpenLibrary: { [weak self] in self?.selectTab(.biblioteca) },
            onOpenReader: { [weak self] documentID in
                self?.openReader(documentID, on: .inicio)
            },
            onOpenAccount: { [weak self] in self?.presentAccount() }
        ))
        let library = UINavigationController(rootViewController: LibraryViewController(
            context: context,
            importer: importer,
            client: client,
            onOpenReader: { [weak self] documentID in
                self?.openReader(documentID, on: .biblioteca)
            }
        ))
        let repaso = UINavigationController(rootViewController: RepasoHomeViewController(
            context: context,
            onOpenLibrary: { [weak self] in self?.selectTab(.biblioteca) },
            onOpenRepaso: { [weak self] route in self?.pushRepasoRoute(route) },
            onOpenReader: { [weak self] documentID, paragraphID in
                self?.openReaderFromRepaso(documentID: documentID, paragraphID: paragraphID)
            }
        ))

        let tabController = MargenTabBarController()
        tabController.viewControllers = [home, library, repaso]
        tabController.selectedIndex = AppTab.inicio.index
        for (index, tab) in AppTab.allCases.enumerated() {
            let item = UITabBarItem(title: tab.title, image: UIImage(systemName: tab.systemImage), tag: index)
            let controller = tabController.viewControllers?[index]
            controller?.tabBarItem = item
        }
        addChild(tabController)
        view.addSubview(tabController.view)
        tabController.view.frame = view.bounds
        tabController.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        tabController.didMove(toParent: self)
        self.tabController = tabController

        presentLaunchOverlay()
    }

    // MARK: - Cross-tab navigation

    func selectTab(_ tab: AppTab) {
        tabController?.selectedIndex = tab.index
    }

    /// Opening Biblioteca from Inicio switches tabs; a reader is always
    /// pushed on the Biblioteca stack, so Back returns to the list.
    private func openReader(_ documentID: UUID, on tab: AppTab) {
        selectTab(tab)
        guard let navigation = tabController?.viewControllers?[tab.index] as? UINavigationController else { return }
        let reader = ReaderViewController(documentID: documentID, client: client, analytics: analytics)
        reader.hidesBottomBarWhenPushed = true
        navigation.pushViewController(reader, animated: true)
    }

    private func openReaderFromRepaso(documentID: UUID, paragraphID: UUID?) {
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
        navigation.pushViewController(reader, animated: true)
    }

    private func presentAccount() {
        let account = AccountViewController(auth: auth, analytics: analytics)
        let navigation = UINavigationController(rootViewController: account)
        navigation.modalPresentationStyle = .pageSheet
        present(navigation, animated: true)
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

    private func presentLaunchOverlay() {
        let overlay = LaunchOverlayView(frame: view.bounds)
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        let tap = UITapGestureRecognizer(target: self, action: #selector(dismissLaunch))
        overlay.addGestureRecognizer(tap)
        view.addSubview(overlay)
        launchOverlay = overlay
    }

    private func scheduleLaunchDismiss() {
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        DispatchQueue.main.asyncAfter(deadline: .now() + (reduceMotion ? 0.45 : 1.15)) { [weak self] in
            guard let overlay = self?.launchOverlay, overlay.superview != nil else { return }
            if reduceMotion {
                self?.dismissLaunch()
            } else {
                UIView.transition(
                    with: overlay,
                    duration: 0.3,
                    options: [.transitionCrossDissolve, .curveEaseOut]
                ) {} completion: { _ in self?.dismissLaunch() }
            }
        }
    }

    @objc private func dismissLaunch() {
        launchOverlay?.removeFromSuperview()
        launchOverlay = nil
    }
}

final class MargenTabBarController: UITabBarController {}

extension AppTab {
    var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}
