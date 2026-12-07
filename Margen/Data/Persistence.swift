import Combine
import CoreData

enum ReadingFormat: String, Codable, Sendable, Equatable {
    case txt
    case pdf
    case epub
}

extension ReadingFormat {
    var displayName: String {
        switch self {
        case .txt: "TXT"
        case .pdf: "PDF"
        case .epub: "EPUB"
        }
    }
}

enum ImportState: String, Codable, Sendable, Equatable {
    case importing
    case ready
    case partial
    case failed
}

/// A section is one reading-order resource in an EPUB, one page in a PDF, or
/// the single body of a plain-text document.
struct DocumentSection: Codable, Hashable, Identifiable, Sendable {
    let index: Int
    let title: String

    var id: Int { index }
}

@objc(ReadingDocument)
final class ReadingDocument: NSManagedObject {
    @NSManaged var id: UUID
    @NSManaged var title: String
    @NSManaged var importedAt: Date
    @NSManaged var originalText: String
    @NSManaged var lastParagraphID: UUID?
    @NSManaged var paragraphs: Set<ReadingParagraph>

    // Added in the first-version model. All are optional or have defaults so a
    // v1 SQLite store can migrate with Core Data's inferred mapping.
    @NSManaged var lastOpenedAt: Date?
    @NSManaged var formatRaw: String?
    @NSManaged var sourceFileName: String?
    @NSManaged var sourceRelativePath: String?
    @NSManaged var importStateRaw: String?
    @NSManaged var importCursor: Int64
    @NSManaged var importTotal: Int64
    @NSManaged var importError: String?
    @NSManaged var paragraphCount: Int64
    @NSManaged var sectionsData: Data?
    @NSManaged var missingPagesData: Data?
    @NSManaged var reviews: Set<ReviewSession>

    var format: ReadingFormat {
        ReadingFormat(rawValue: formatRaw ?? "") ?? .txt
    }

    var importState: ImportState {
        ImportState(rawValue: importStateRaw ?? "") ?? .ready
    }

    var orderedParagraphs: [ReadingParagraph] {
        paragraphs.sorted { $0.position < $1.position }
    }

    var sections: [DocumentSection] {
        guard let sectionsData,
              let decoded = try? JSONDecoder().decode([DocumentSection].self, from: sectionsData)
        else { return [] }
        return decoded.sorted { $0.index < $1.index }
    }

    var missingPages: [Int] {
        guard let missingPagesData,
              let decoded = try? JSONDecoder().decode([Int].self, from: missingPagesData)
        else { return [] }
        return decoded.sorted()
    }

    var storedSourceURL: URL? {
        guard let sourceRelativePath else { return nil }
        let url = DocumentStorage.sourcesDirectory.appendingPathComponent(sourceRelativePath)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    var resumableParagraphID: UUID? {
        guard let lastParagraphID, paragraphExists(lastParagraphID) else { return nil }
        return lastParagraphID
    }

    func savePosition(_ id: UUID) throws {
        guard let context = managedObjectContext, lastParagraphID != id, paragraphExists(id) else { return }
        let previousPosition = lastParagraphID
        lastParagraphID = id
        do {
            try context.save()
        } catch {
            lastParagraphID = previousPosition
            throw error
        }
    }

    func recordOpened() {
        lastOpenedAt = .now
        try? managedObjectContext?.save()
    }

    /// A targeted fetch avoids faulting the whole paragraph relationship when a
    /// reader saves progress in a long book.
    private func paragraphExists(_ id: UUID) -> Bool {
        guard let context = managedObjectContext else { return false }
        let request = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
        request.predicate = NSPredicate(format: "id == %@ AND document == %@", id as CVarArg, self)
        request.fetchLimit = 1
        return ((try? context.fetch(request))?.isEmpty == false)
    }
}

@objc(ReadingParagraph)
final class ReadingParagraph: NSManagedObject {
    @NSManaged var id: UUID
    @NSManaged var position: Int64
    @NSManaged var text: String

    @NSManaged var sectionIndex: Int64
    @NSManaged var sectionTitle: String?
    @NSManaged var orderInSection: Int64
    @NSManaged var kindRaw: String?
    @NSManaged var document: ReadingDocument?

    var kind: ParagraphKind {
        ParagraphKind(rawValue: kindRaw ?? "") ?? .body
    }
}

enum ParagraphKind: String, Codable, Sendable, Equatable {
    case body
    case heading
    case quote
    case footnote
    /// The paragraph holds an embedded image. `text` stores the image path
    /// relative to the storage root, not readable text.
    case image
}

@objc(ReviewSession)
final class ReviewSession: NSManagedObject {
    @NSManaged var id: UUID
    @NSManaged var createdAt: Date
    @NSManaged var sectionIndex: Int64
    @NSManaged var sectionTitle: String
    @NSManaged var firstParagraphID: UUID
    @NSManaged var lastParagraphID: UUID
    @NSManaged var questionsData: Data
    @NSManaged var answersData: Data?
    @NSManaged var completedAt: Date?
    @NSManaged var document: ReadingDocument?

    var questions: [ReviewQuestion] {
        ReviewPayloadCodec.decodeQuestions(questionsData)
    }

    var answers: [Int?] {
        ReviewPayloadCodec.decodeAnswers(answersData)
    }

    var score: Int {
        let questions = questions
        let answers = answers
        guard questions.count == answers.count else { return 0 }
        return zip(questions, answers).reduce(into: 0) { result, pair in
            if pair.1 == pair.0.correctIndex { result += 1 }
        }
    }

    var isCompleted: Bool { completedAt != nil && answersData != nil }
}

@MainActor
final class Persistence: ObservableObject {
    @Published private(set) var context: NSManagedObjectContext?
    @Published private(set) var error: Error?

    let container: NSPersistentContainer

    init(storeURL: URL? = nil, inMemory: Bool = false) {
        container = Self.makeContainer(storeURL: storeURL, inMemory: inMemory)
        load()
    }

    private func load() {
        let container = self.container
        Task { @MainActor [weak self] in
            do {
                try await Self.load(container)
                guard let self else { return }
                let context = container.viewContext
                context.automaticallyMergesChangesFromParent = true
                context.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
                self.context = context
                self.markInterruptedImportsAsPartial(in: context)
            } catch {
                self?.error = error
            }
        }
    }

    /// An import cannot outlive the process. Any document still marked as
    /// importing when the store opens is resumable from its saved cursor.
    private func markInterruptedImportsAsPartial(in context: NSManagedObjectContext) {
        let request = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        request.predicate = NSPredicate(format: "importStateRaw == %@", ImportState.importing.rawValue)
        guard let documents = try? context.fetch(request), !documents.isEmpty else { return }
        for document in documents {
            document.importStateRaw = ImportState.partial.rawValue
            document.importError = "La importación se interrumpió. Puedes continuarla."
        }
        try? context.save()
    }

    func newBackgroundContext() -> NSManagedObjectContext {
        let context = NSManagedObjectContext(concurrencyType: .privateQueueConcurrencyType)
        context.persistentStoreCoordinator = container.persistentStoreCoordinator
        context.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy
        context.automaticallyMergesChangesFromParent = true
        return context
    }

    static func makeContainer(storeURL: URL? = nil, inMemory: Bool = false) -> NSPersistentContainer {
        let container = NSPersistentContainer(name: "Margen", managedObjectModel: makeModel())
        let description = NSPersistentStoreDescription()
        if inMemory {
            description.type = NSInMemoryStoreType
        } else {
            description.url = storeURL ?? defaultStoreURL()
        }
        description.shouldMigrateStoreAutomatically = true
        description.shouldInferMappingModelAutomatically = true
        container.persistentStoreDescriptions = [description]
        return container
    }

    static func load(_ container: NSPersistentContainer) async throws {
        if let description = container.persistentStoreDescriptions.first,
           description.type != NSInMemoryStoreType,
           let storeURL = description.url {
            try migrateStoreIfNeeded(at: storeURL)
        }
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            container.loadPersistentStores { _, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            }
        }
    }

    /// A v1 store has no model file in the bundle, so lightweight migration is
    /// performed explicitly from the reproduced v1 model. Only additive
    /// changes are expected; anything else surfaces as a load error instead of
    /// discarding the reader's documents.
    static func migrateStoreIfNeeded(at storeURL: URL) throws {
        try recoverInterruptedMigration(at: storeURL)
        guard FileManager.default.fileExists(atPath: storeURL.path) else { return }
        let destination = makeModel()
        let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(
            ofType: NSSQLiteStoreType,
            at: storeURL,
            options: nil
        )
        guard !destination.isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata) else {
            return
        }

        let source = makeLegacyModel()
        let mapping = try NSMappingModel.inferredMappingModel(
            forSourceModel: source,
            destinationModel: destination
        )
        let fileManager = FileManager.default
        let temporaryURL = storeURL
            .deletingLastPathComponent()
            .appendingPathComponent("\(storeURL.lastPathComponent).migration-\(UUID().uuidString)")
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: destination)
        defer {
            if fileManager.fileExists(atPath: temporaryURL.path) {
                try? coordinator.destroyPersistentStore(at: temporaryURL, ofType: NSSQLiteStoreType)
            }
        }
        let manager = NSMigrationManager(sourceModel: source, destinationModel: destination)
        try manager.migrateStore(
            from: storeURL,
            sourceType: NSSQLiteStoreType,
            options: nil,
            with: mapping,
            toDestinationURL: temporaryURL,
            destinationType: NSSQLiteStoreType,
            destinationOptions: nil
        )
        let backupURL = storeURL
            .deletingLastPathComponent()
            .appendingPathComponent("\(storeURL.lastPathComponent).backup-\(UUID().uuidString)")
        // Let Core Data copy and replace the SQLite store with its WAL files.
        try coordinator.replacePersistentStore(
            at: backupURL, withPersistentStoreFrom: storeURL, ofType: NSSQLiteStoreType
        )
        try coordinator.replacePersistentStore(
            at: storeURL, withPersistentStoreFrom: temporaryURL, ofType: NSSQLiteStoreType
        )
        try? coordinator.destroyPersistentStore(at: backupURL, ofType: NSSQLiteStoreType)
    }

    /// Restores a retained backup if the original store is missing.
    private static func recoverInterruptedMigration(at storeURL: URL) throws {
        let fileManager = FileManager.default
        guard !fileManager.fileExists(atPath: storeURL.path) else { return }
        let directory = storeURL.deletingLastPathComponent()
        let prefix = "\(storeURL.lastPathComponent).backup-"
        guard let entries = try? fileManager.contentsOfDirectory(atPath: directory.path) else { return }
        guard let backup = entries.filter({
            $0.hasPrefix(prefix) && UUID(uuidString: String($0.dropFirst(prefix.count))) != nil
        }).sorted().last else { return }
        let backupURL = directory.appendingPathComponent(backup)
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: makeLegacyModel())
        try coordinator.replacePersistentStore(
            at: storeURL, withPersistentStoreFrom: backupURL, ofType: NSSQLiteStoreType
        )
    }

    /// The exact programmatic model used by the v1 base commit. It is kept
    /// only for migrating stores created before this branch.
    static func makeLegacyModel() -> NSManagedObjectModel {
        let document = NSEntityDescription()
        document.name = "ReadingDocument"
        document.managedObjectClassName = NSStringFromClass(ReadingDocument.self)

        let paragraph = NSEntityDescription()
        paragraph.name = "ReadingParagraph"
        paragraph.managedObjectClassName = NSStringFromClass(ReadingParagraph.self)

        let paragraphs = NSRelationshipDescription()
        paragraphs.name = "paragraphs"
        paragraphs.destinationEntity = paragraph
        paragraphs.minCount = 0
        paragraphs.maxCount = 0
        paragraphs.deleteRule = .cascadeDeleteRule
        paragraphs.isOptional = true

        let owner = NSRelationshipDescription()
        owner.name = "document"
        owner.destinationEntity = document
        owner.minCount = 1
        owner.maxCount = 1
        owner.deleteRule = .nullifyDeleteRule
        paragraphs.inverseRelationship = owner
        owner.inverseRelationship = paragraphs

        func attribute(_ name: String, _ type: NSAttributeType, optional: Bool = false) -> NSAttributeDescription {
            let property = NSAttributeDescription()
            property.name = name
            property.attributeType = type
            property.isOptional = optional
            return property
        }

        document.properties = [
            attribute("id", .UUIDAttributeType),
            attribute("title", .stringAttributeType),
            attribute("importedAt", .dateAttributeType),
            attribute("originalText", .stringAttributeType),
            attribute("lastParagraphID", .UUIDAttributeType, optional: true),
            paragraphs,
        ]
        paragraph.properties = [
            attribute("id", .UUIDAttributeType),
            attribute("position", .integer64AttributeType),
            attribute("text", .stringAttributeType),
            owner,
        ]

        let model = NSManagedObjectModel()
        model.entities = [document, paragraph]
        return model
    }

    static func defaultStoreURL() -> URL {
        NSPersistentContainer.defaultDirectoryURL().appendingPathComponent("Margen.sqlite")
    }

    /// Model version 2. `ReadingDocument` and `ReadingParagraph` keep every v1
    /// attribute; the additions are optional or carry defaults for lightweight
    /// migration. `ReviewSession` is a new, additive entity.
    static func makeModel() -> NSManagedObjectModel {
        let document = NSEntityDescription()
        document.name = "ReadingDocument"
        document.managedObjectClassName = NSStringFromClass(ReadingDocument.self)

        let paragraph = NSEntityDescription()
        paragraph.name = "ReadingParagraph"
        paragraph.managedObjectClassName = NSStringFromClass(ReadingParagraph.self)

        let review = NSEntityDescription()
        review.name = "ReviewSession"
        review.managedObjectClassName = NSStringFromClass(ReviewSession.self)

        let paragraphs = NSRelationshipDescription()
        paragraphs.name = "paragraphs"
        paragraphs.destinationEntity = paragraph
        paragraphs.minCount = 0
        paragraphs.maxCount = 0
        paragraphs.deleteRule = .cascadeDeleteRule
        paragraphs.isOptional = true

        let owner = NSRelationshipDescription()
        owner.name = "document"
        owner.destinationEntity = document
        owner.minCount = 1
        owner.maxCount = 1
        owner.deleteRule = .nullifyDeleteRule
        paragraphs.inverseRelationship = owner
        owner.inverseRelationship = paragraphs

        let reviews = NSRelationshipDescription()
        reviews.name = "reviews"
        reviews.destinationEntity = review
        reviews.minCount = 0
        reviews.maxCount = 0
        reviews.deleteRule = .cascadeDeleteRule
        reviews.isOptional = true

        let reviewOwner = NSRelationshipDescription()
        reviewOwner.name = "document"
        reviewOwner.destinationEntity = document
        reviewOwner.minCount = 1
        reviewOwner.maxCount = 1
        reviewOwner.deleteRule = .nullifyDeleteRule
        reviews.inverseRelationship = reviewOwner
        reviewOwner.inverseRelationship = reviews

        document.properties = [
            attribute("id", .UUIDAttributeType),
            attribute("title", .stringAttributeType),
            attribute("importedAt", .dateAttributeType),
            attribute("originalText", .stringAttributeType),
            attribute("lastParagraphID", .UUIDAttributeType, optional: true),
            attribute("lastOpenedAt", .dateAttributeType, optional: true),
            attribute("formatRaw", .stringAttributeType, optional: true),
            attribute("sourceFileName", .stringAttributeType, optional: true),
            attribute("sourceRelativePath", .stringAttributeType, optional: true),
            attribute("importStateRaw", .stringAttributeType, optional: true),
            attribute("importCursor", .integer64AttributeType, defaultValue: 0),
            attribute("importTotal", .integer64AttributeType, defaultValue: 0),
            attribute("importError", .stringAttributeType, optional: true),
            attribute("paragraphCount", .integer64AttributeType, defaultValue: 0),
            attribute("sectionsData", .binaryDataAttributeType, optional: true),
            attribute("missingPagesData", .binaryDataAttributeType, optional: true),
            paragraphs,
            reviews,
        ]
        paragraph.properties = [
            attribute("id", .UUIDAttributeType),
            attribute("position", .integer64AttributeType),
            attribute("text", .stringAttributeType),
            attribute("sectionIndex", .integer64AttributeType, defaultValue: 0),
            attribute("sectionTitle", .stringAttributeType, optional: true),
            attribute("orderInSection", .integer64AttributeType, defaultValue: 0),
            attribute("kindRaw", .stringAttributeType, optional: true),
            owner,
        ]
        review.properties = [
            attribute("id", .UUIDAttributeType),
            attribute("createdAt", .dateAttributeType),
            attribute("sectionIndex", .integer64AttributeType),
            attribute("sectionTitle", .stringAttributeType),
            attribute("firstParagraphID", .UUIDAttributeType),
            attribute("lastParagraphID", .UUIDAttributeType),
            attribute("questionsData", .binaryDataAttributeType),
            attribute("answersData", .binaryDataAttributeType, optional: true),
            attribute("completedAt", .dateAttributeType, optional: true),
            reviewOwner,
        ]

        let model = NSManagedObjectModel()
        model.entities = [document, paragraph, review]
        return model
    }

    private static func attribute(
        _ name: String,
        _ type: NSAttributeType,
        optional: Bool = false,
        defaultValue: Any? = nil
    ) -> NSAttributeDescription {
        let property = NSAttributeDescription()
        property.name = name
        property.attributeType = type
        property.isOptional = optional
        property.defaultValue = defaultValue
        return property
    }
}
