import Combine
import CoreData
import SwiftUI

@main
struct MargenApp: App {
    @StateObject private var persistence = Persistence()
    @StateObject private var importer = ImportCoordinator()

    var body: some Scene {
        WindowGroup {
            AppRootView(persistence: persistence, importer: importer)
        }
    }
}

struct AppRootView: View {
    @ObservedObject var persistence: Persistence
    @ObservedObject var importer: ImportCoordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedTab: AppTab = .inicio
    @State private var homePath: [HomeRoute] = []
    @State private var libraryPath: [LibraryRoute] = []
    @State private var repasoPath: [RepasoRoute] = []
    @State private var showsLaunch = true
    private let client = ReaderAPI()

    var body: some View {
        ZStack {
            if let context = persistence.context {
                TabView(selection: $selectedTab) {
                    homeStack
                        .tabItem {
                            Label(AppTab.inicio.title, systemImage: AppTab.inicio.systemImage)
                        }
                        .tag(AppTab.inicio)

                    libraryStack
                        .tabItem {
                            Label(AppTab.biblioteca.title, systemImage: AppTab.biblioteca.systemImage)
                        }
                        .tag(AppTab.biblioteca)

                    repasoStack
                        .tabItem {
                            Label(AppTab.repaso.title, systemImage: AppTab.repaso.systemImage)
                        }
                        .tag(AppTab.repaso)
                }
                .environment(\.managedObjectContext, context)
            } else if let error = persistence.error {
                ContentUnavailableView(
                    "No se pudo abrir la biblioteca",
                    systemImage: "externaldrive.badge.exclamationmark",
                    description: Text(error.localizedDescription)
                )
            } else {
                ProgressView("Abriendo biblioteca…")
            }
        }
        // One shared owner sets the warm accent for every control, tab, and
        // sheet; views otherwise keep native semantic system colors.
        .tint(MargenTheme.accent)
        .overlay(alignment: .center) {
            if showsLaunch {
                LaunchView()
                    .transition(.opacity)
                    .onTapGesture { showsLaunch = false }
            }
        }
        .environmentObject(importer)
        .task {
            // One open per day feeds the reading streak shown on Inicio.
            ReadingStreak.shared.recordOpen()
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSManagedObjectContextDidSave)) { notification in
            guard let saved = notification.object as? NSManagedObjectContext,
                  let context = persistence.context,
                  saved !== context
            else { return }
            Task { @MainActor in
                context.mergeChanges(fromContextDidSave: notification)
            }
        }
        .task {
            if reduceMotion {
                try? await Task.sleep(for: .milliseconds(450))
                showsLaunch = false
            } else {
                try? await Task.sleep(for: .milliseconds(1_150))
                withAnimation(.easeOut(duration: 0.3)) { showsLaunch = false }
            }
        }
    }

    private var homeStack: some View {
        NavigationStack(path: $homePath) {
            HomeView(onOpenLibrary: { selectedTab = .biblioteca })
                .navigationDestination(for: HomeRoute.self) { route in
                    switch route {
                    case let .reader(id):
                        ReaderView(documentID: id, client: client)
                    }
                }
        }
    }

    private var libraryStack: some View {
        NavigationStack(path: $libraryPath) {
            LibraryView(client: client, path: $libraryPath)
                .navigationDestination(for: LibraryRoute.self) { route in
                    switch route {
                    case let .reader(id):
                        ReaderView(documentID: id, client: client)
                    }
                }
        }
    }

    private var repasoStack: some View {
        NavigationStack(path: $repasoPath) {
            RepasoHomeView(
                onOpenLibrary: { selectedTab = .biblioteca },
                onOpenRepaso: { repasoPath.append($0) },
                onOpenReader: { documentID, paragraphID in
                    repasoPath.append(.reader(documentID: documentID, paragraphID: paragraphID))
                }
            )
            .navigationDestination(for: RepasoRoute.self) { route in
                switch route {
                case let .repaso(documentID, currentParagraphID, initialSessionID):
                    RepasoView(
                        documentID: documentID,
                        client: client,
                        currentParagraphID: currentParagraphID,
                        initialSessionID: initialSessionID,
                        showsCloseButton: false
                    ) { paragraphID in
                        repasoPath.append(
                            RepasoRouting.citationRoute(
                                documentID: documentID,
                                sourceParagraphID: paragraphID
                            )
                        )
                    }
                case let .reader(documentID, paragraphID):
                    ReaderView(
                        documentID: documentID,
                        initialParagraphID: paragraphID,
                        client: client,
                        showsRepasoShortcut: false
                    )
                }
            }
        }
    }
}