import CoreData
import Foundation
import os

/// One example document bundled with the app. `documentID` is fixed per
/// resource, so the automatic first-launch pass and every later launch
/// address the same Core Data record; ordinary manual imports still generate
/// a fresh UUID each time.
struct DefaultLibrarySeed: Identifiable, Sendable {
    let documentID: UUID
    /// Bundle resource name without the extension. It is also the fixture
    /// file name used by the parity tests, so TXT and PDF titles match.
    let resourceName: String
    let pathExtension: String
    /// Reader-facing title expected after import: TXT and PDF take it from
    /// the file name, EPUB from publication metadata with the file-name
    /// fallback.
    let expectedTitle: String

    var id: UUID { documentID }
    var fileName: String { "\(resourceName).\(pathExtension)" }
}

/// The exact examples shipped with the app, in import order: TXT, PDF, EPUB.
enum DefaultLibrary {
    static let seeds: [DefaultLibrarySeed] = [
        DefaultLibrarySeed(
            documentID: UUID(uuidString: "B5D2A6E1-1A11-4E1F-9E2A-3C4D5E6F7A81")!,
            resourceName: "Cuentos de amor de locura y de muerte",
            pathExtension: "txt",
            expectedTitle: "Cuentos de amor de locura y de muerte"
        ),
        DefaultLibrarySeed(
            documentID: UUID(uuidString: "C7E3B8F2-2B22-4F3A-8D5B-4D5E6F7A8B92")!,
            resourceName: "El ciclo del agua",
            pathExtension: "pdf",
            expectedTitle: "El ciclo del agua"
        ),
        DefaultLibrarySeed(
            documentID: UUID(uuidString: "D9F4C9A3-3C33-4A4B-9C6C-5E6F7A8B9CA3")!,
            resourceName: "Don Quijote",
            pathExtension: "epub",
            expectedTitle: "Don Quijote"
        ),
    ]

    /// The resources are copied flat into the app bundle, so the lookup goes
    /// through `Bundle` and never exposes a development-machine path.
    static func bundleURL(for seed: DefaultLibrarySeed, in bundle: Bundle) -> URL? {
        bundle.url(forResource: seed.resourceName, withExtension: seed.pathExtension)
    }
}

/// Adds the bundled examples to the library on first launch, one at a time,
/// through the same `ImportCoordinator` and `ImportEngine` the manual picker
/// uses. It never presents the manual progress sheet: Biblioteca observes the
/// gradual Core Data saves on its own, and reading stays available throughout.
@MainActor
final class DefaultLibraryImporter {
    /// Snapshot of the Core Data row a seed already owns, if any.
    private enum SeedRecord {
        case ready
        case absent
        case resumable(title: String, completed: Int, total: Int)
        /// A failed row whose retained source is gone cannot resume; the row
        /// stays visible in Biblioteca and nothing is imported over it.
        case unrecoverable
    }

    static func completionKey(for seed: DefaultLibrarySeed) -> String {
        "defaultLibrary.completed.\(seed.documentID.uuidString)"
    }

    private let importer: ImportCoordinator
    private let defaults: UserDefaults
    private let locateResource: @MainActor (DefaultLibrarySeed) -> URL?
    private let logger = Logger(subsystem: "app.margen.reader", category: "default-library")
    private var passInFlight = false

    init(
        importer: ImportCoordinator,
        defaults: UserDefaults = .standard,
        locateResource: @escaping @MainActor (DefaultLibrarySeed) -> URL? = { DefaultLibrary.bundleURL(for: $0, in: .main) }
    ) {
        self.importer = importer
        self.defaults = defaults
        self.locateResource = locateResource
    }

    func isComplete(_ seed: DefaultLibrarySeed) -> Bool {
        defaults.bool(forKey: Self.completionKey(for: seed))
    }

    private func markComplete(_ seed: DefaultLibrarySeed) {
        defaults.set(true, forKey: Self.completionKey(for: seed))
    }

    /// Runs once per session, after the store is open and interrupted imports
    /// have already been reconciled to `.partial`. Each seed gets exactly one
    /// attempt; an independent failure never suppresses the other examples.
    /// A store lookup failure halts the pass instead of writing on top of an
    /// unreliable store.
    func importPendingSeeds(
        context: NSManagedObjectContext,
        seeds: [DefaultLibrarySeed] = DefaultLibrary.seeds
    ) async {
        guard !passInFlight else { return }
        passInFlight = true
        defer { passInFlight = false }

        for seed in seeds {
            guard !isComplete(seed) else { continue }
            guard locateResource(seed) != nil else {
                logger.error("El ejemplo «\(seed.expectedTitle, privacy: .public)» no está disponible en esta instalación; se omite en este inicio.")
                continue
            }
            do {
                try await importSeed(seed, context: context)
            } catch {
                logger.error("La biblioteca no respondió correctamente; se detiene la importación de ejemplos en este inicio.")
                return
            }
        }
    }

    private func importSeed(_ seed: DefaultLibrarySeed, context: NSManagedObjectContext) async throws {
        repeat {
            await importer.waitForAutomaticImportSlot()
        } while !importer.isIdleForAutomaticImport

        // Read and act on the same main-actor turn. A manual session that ran
        // while we waited may have resumed or removed this example.
        guard !isComplete(seed) else { return }
        switch try recordState(for: seed.documentID, in: context) {
        case .ready:
            markComplete(seed)
            return
        case .absent:
            guard let url = locateResource(seed),
                  importer.start(
                    url: url,
                    context: context,
                    preferredDocumentID: seed.documentID,
                    origin: .bundledExample
                  ) else {
                logger.error("El ejemplo «\(seed.expectedTitle, privacy: .public)» no se pudo encolar; se reintenta en el próximo inicio.")
                return
            }
        case let .resumable(title, completed, total):
            importer.resume(
                documentID: seed.documentID,
                context: context,
                title: title,
                completed: completed,
                total: total,
                origin: .bundledExample
            )
        case .unrecoverable:
            logger.error("El ejemplo «\(seed.expectedTitle, privacy: .public)» quedó sin archivo de origen; se conserva su estado.")
            return
        }

        await importer.waitForIdle()
        try reconcileAfterRun(seed, context: context)
    }

    /// Biblioteca calls this after a bundled example's deletion committed.
    /// The example stays deleted — including a deletion that happened before
    /// the normal completion reconciliation — so later passes never re-add
    /// it. Any other identity is an ordinary document and gets no marker, and
    /// a failed deletion never reaches this call.
    static func recordBundledDocumentRemoval(
        _ documentID: UUID,
        defaults: UserDefaults = .standard,
        seeds: [DefaultLibrarySeed] = DefaultLibrary.seeds
    ) {
        guard let seed = seeds.first(where: { $0.documentID == documentID }) else { return }
        defaults.set(true, forKey: completionKey(for: seed))
    }

    /// The unit-test host launches the whole app. Automatic loading stays a
    /// product behavior: under XCTest the app instance skips the pass, so a
    /// test run never auto-imports into the host app's own store.
    static var shouldRunAutomatically: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil
    }

    /// Reads the durable outcome of a finished run from the store itself, so
    /// the decision never depends on shared coordinator state that a manual
    /// import could already have replaced. Only a committed `.ready` row
    /// marks the seed complete; partial, failed, or missing rows stay
    /// eligible for a later launch.
    private func reconcileAfterRun(_ seed: DefaultLibrarySeed, context: NSManagedObjectContext) throws {
        switch try recordState(for: seed.documentID, in: context) {
        case .ready:
            markComplete(seed)
        case .absent:
            logger.error("El ejemplo «\(seed.expectedTitle, privacy: .public)» terminó sin guardarse; se reintenta en el próximo inicio.")
        case .resumable:
            logger.error("El ejemplo «\(seed.expectedTitle, privacy: .public)» quedó incompleto; se continúa en el próximo inicio.")
        case .unrecoverable:
            logger.error("El ejemplo «\(seed.expectedTitle, privacy: .public)» falló; se conserva su estado en Biblioteca.")
        }
    }

    /// Lookup errors propagate as errors; only a clean fetch decides absence.
    private func recordState(
        for documentID: UUID,
        in context: NSManagedObjectContext
    ) throws -> SeedRecord {
        try context.performAndWait {
            let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
            request.predicate = NSPredicate(format: "id == %@", documentID as CVarArg)
            request.fetchLimit = 1
            request.shouldRefreshRefetchedObjects = true
            guard let document = try context.fetch(request).first else { return SeedRecord.absent }
            let snapshot = SeedRecord.resumable(
                title: document.title,
                completed: Int(document.importCursor),
                total: Int(document.importTotal)
            )
            switch document.importState {
            case .ready:
                return SeedRecord.ready
            case .importing:
                // Recovery normally marks interrupted imports partial before
                // this pass runs; treat any leftover as resumable anyway.
                return snapshot
            case .partial, .failed:
                return document.storedSourceURL != nil ? snapshot : SeedRecord.unrecoverable
            }
        }
    }
}
