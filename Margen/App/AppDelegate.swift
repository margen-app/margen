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
    private let client = ReaderAPI()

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

        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = RootContainerViewController(
            persistence: persistence,
            importer: importer,
            client: client
        )
        window.makeKeyAndVisible()
        self.window = window
    }
}

/// Owns the tab root once the store is open, the launch transition, and the
/// merge of background-context saves into the view context.
final class RootContainerViewController: UIViewController {
    private let persistence: Persistence
    private let importer: ImportCoordinator
    private let client: ReaderAPI

    private var tabController: MargenTabBarController?
    private var launchOverlay: LaunchOverlayView?
    private var cancellables: Set<AnyCancellable> = []

    init(persistence: Persistence, importer: ImportCoordinator, client: ReaderAPI) {
        self.persistence = persistence
        self.importer = importer
        self.client = client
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

        showOpening()
        scheduleLaunchDismiss()
    }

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

        let homeController = UIStoryboard(name: "Inicio", bundle: nil).instantiateViewController(
            identifier: "HomeViewController"
        ) { coder in
            HomeViewController(
                coder: coder,
                context: context,
                importer: self.importer,
                streak: ReadingStreak.shared,
                onOpenLibrary: { [weak self] in self?.selectTab(.biblioteca) },
                onOpenReader: { [weak self] id in self?.openReader(id, on: .inicio) },
                onOpenRepaso: { [weak self] in self?.selectTab(.repaso) }
            )
        }
        let libraryController = UIStoryboard(name: "Biblioteca", bundle: nil).instantiateViewController(
            identifier: "LibraryViewController"
        ) { coder in
            LibraryViewController(
                coder: coder,
                context: context,
                importer: self.importer,
                client: self.client,
                onOpenReader: { [weak self] id in self?.openReader(id, on: .biblioteca) }
            )
        }
        let home = UINavigationController(rootViewController: homeController)
        let library = UINavigationController(rootViewController: libraryController)
        for navigation in [home, library] {
            navigation.delegate = self
            navigation.setNavigationBarHidden(true, animated: false)
        }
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
        let reader = ReaderViewController(documentID: documentID, client: client)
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
            showsRepasoShortcut: false
        )
        reader.hidesBottomBarWhenPushed = true
        navigation.pushViewController(reader, animated: true)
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

final class MargenTabBarController: UITabBarController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let appearance = UITabBarAppearance()
        appearance.configureWithOpaqueBackground()
        appearance.backgroundColor = MargenTheme.TabContent.surface
        appearance.shadowColor = MargenTheme.TabContent.border
        let tabHighlight = UIGraphicsImageRenderer(size: CGSize(width: 84, height: 44)).image { _ in
            UIColor.white.setFill()
            UIBezierPath(roundedRect: CGRect(x: 0, y: 3, width: 84, height: 38), cornerRadius: 19).fill()
        }
        appearance.selectionIndicatorImage = tabHighlight.withRenderingMode(.alwaysTemplate)
        appearance.selectionIndicatorTintColor = MargenTheme.TabContent.selectedTab

        for layout in [
            appearance.stackedLayoutAppearance,
            appearance.inlineLayoutAppearance,
            appearance.compactInlineLayoutAppearance,
        ] {
            layout.normal.iconColor = .secondaryLabel
            layout.normal.titleTextAttributes = [.foregroundColor: UIColor.secondaryLabel]
            layout.selected.iconColor = MargenTheme.TabContent.text
            layout.selected.titleTextAttributes = [
                .foregroundColor: MargenTheme.TabContent.text,
                .font: UIFont.systemFont(ofSize: 10, weight: .semibold),
            ]
        }
        tabBar.standardAppearance = appearance
        tabBar.scrollEdgeAppearance = appearance
    }
}

extension AppTab {
    var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
}
