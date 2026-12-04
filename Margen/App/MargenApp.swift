import SwiftUI

@main
struct MargenApp: App {
    @StateObject private var persistence = Persistence()

    var body: some Scene {
        WindowGroup {
            if let context = persistence.context {
                LibraryView(client: ReaderAPI())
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
    }
}
