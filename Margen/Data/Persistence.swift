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

    // Added with the reading-tools model. All are optional or carry defaults
    // so a v2 SQLite store migrates with Core Data's inferred mapping.
    /// When the reader opted in during or after import to prepare Deepgram
    /// audio for the whole book. Nil means the book never opted in.
    @NSManaged var audioOptInAt: Date?
    @NSManaged var bookmarks: Set<ReaderBookmark>
    @NSManaged var annotations: Set<ReaderAnnotation>
    @NSManaged var preparedChunks: Set<PreparedAudioChunk>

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

/// A reader-placed bookmark. Explicitly distinct from the automatic reading
/// progress: it routes back into this document at a stable location.
@objc(ReaderBookmark)
final class ReaderBookmark: NSManagedObject {
    @NSManaged var id: UUID
    @NSManaged var createdAt: Date
    @NSManaged var sectionIndex: Int64
    @NSManaged var sectionTitle: String?
    /// The paragraph (and display block inside it) the bookmark points at.
    /// For a digital PDF the paragraph is the first of the source page, so a
    /// bookmark is honestly a page bookmark there.
    @NSManaged var paragraphID: UUID
    @NSManaged var blockIndex: Int64
    @NSManaged var label: String?
    @NSManaged var document: ReadingDocument?
}

/// A highlight or a note over an exact UTF-16 range of one imported
/// paragraph. The quoted source text is stored with it, so a reflow or theme
/// change can re-attach the mark to the same characters or discard it instead
/// of pointing at different text.
@objc(ReaderAnnotation)
final class ReaderAnnotation: NSManagedObject {
    @NSManaged var id: UUID
    @NSManaged var createdAt: Date
    @NSManaged var updatedAt: Date
    @NSManaged var sectionIndex: Int64
    @NSManaged var paragraphID: UUID
    /// UTF-16 location and length inside the parent paragraph text.
    @NSManaged var rangeLocation: Int64
    @NSManaged var rangeLength: Int64
    /// The exact source characters the mark covers, kept for validation.
    @NSManaged var quotedText: String
    @NSManaged var noteText: String?
    @NSManaged var document: ReadingDocument?

    var paragraphRange: NSRange {
        NSRange(location: Int(rangeLocation), length: Int(rangeLength))
    }
}

/// One sentence-aware TTS chunk of a book that opted in to prepared audio.
/// The manifest persists pending/ready/failed per chunk so a relaunch never
/// duplicates completed requests. `digestHex` keys the cached audio file; the
/// chunk text itself is recomputed from the stored paragraphs.
@objc(PreparedAudioChunk)
final class PreparedAudioChunk: NSManagedObject {
    enum State: String {
        case pending
        case ready
        case failed
    }

    @NSManaged var id: UUID
    @NSManaged var chunkIndex: Int64
    @NSManaged var digestHex: String
    @NSManaged var stateRaw: String
    @NSManaged var byteCount: Int64
    @NSManaged var errorText: String?
    @NSManaged var updatedAt: Date?
    @NSManaged var document: ReadingDocument?

    var state: State {
        State(rawValue: stateRaw) ?? .pending
    }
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

    /// A v1 or v2 store has no current model file in the bundle, so
    /// lightweight migration is performed explicitly from the reproduced
    /// source model of its own generation. Only additive changes are
    /// expected; anything else surfaces as a load error instead of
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

        // Try the newest known generation first so a v2 store migrates from
        // its own model, and an original v1 store from the legacy one.
        for source in [makeModelVersion2(), makeLegacyModel()] {
            guard source.isConfiguration(withName: nil, compatibleWithStoreMetadata: metadata) else {
                continue
            }
            try migrateStore(at: storeURL, from: source, to: destination)
            return
        }
        // No known source model matches; leave the store untouched and let
        // loadPersistentStores surface the incompatibility.
    }

    private static func migrateStore(
        at storeURL: URL,
        from source: NSManagedObjectModel,
        to destination: NSManagedObjectModel
    ) throws {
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

    /// Model version 2, kept only as a migration source: a store created by
    /// the first-version branch migrates to the current model from here.
    static func makeModelVersion2() -> NSManagedObjectModel {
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

    /// Model version 3, the current store. Everything from version 2 keeps
    /// its identity; the additions are the reading tools (`ReaderBookmark`,
    /// `ReaderAnnotation`), the prepared-audio manifest (`PreparedAudioChunk`),
    /// and the recorded whole-book audio opt-in on `ReadingDocument`. Every
    /// change is additive, so v1 and v2 stores migrate through an inferred
    /// mapping and their records stay readable.
    static func makeModel() -> NSManagedObjectModel {
        // Extend a fresh v2 model in place. Reusing entities owned by the v2
        // model inside a second NSManagedObjectModel raises Core Data's
        // "Can't use an entity in two models" exception during app launch.
        let model = makeModelVersion2()
        let entities = model.entitiesByName

        guard let document = entities["ReadingDocument"] as? NSEntityDescription,
              let paragraph = entities["ReadingParagraph"] as? NSEntityDescription,
              let review = entities["ReviewSession"] as? NSEntityDescription
        else { return model }

        let bookmark = NSEntityDescription()
        bookmark.name = "ReaderBookmark"
        bookmark.managedObjectClassName = NSStringFromClass(ReaderBookmark.self)

        let annotation = NSEntityDescription()
        annotation.name = "ReaderAnnotation"
        annotation.managedObjectClassName = NSStringFromClass(ReaderAnnotation.self)

        let chunk = NSEntityDescription()
        chunk.name = "PreparedAudioChunk"
        chunk.managedObjectClassName = NSStringFromClass(PreparedAudioChunk.self)

        func ownedRelationship(
            _ name: String,
            destination: NSEntityDescription,
            inverse inverseName: String
        ) -> (NSRelationshipDescription, NSRelationshipDescription) {
            let toMany = NSRelationshipDescription()
            toMany.name = name
            toMany.destinationEntity = destination
            toMany.minCount = 0
            toMany.maxCount = 0
            toMany.deleteRule = .cascadeDeleteRule
            toMany.isOptional = true

            let owner = NSRelationshipDescription()
            owner.name = inverseName
            owner.destinationEntity = document
            owner.minCount = 1
            owner.maxCount = 1
            owner.deleteRule = .nullifyDeleteRule
            toMany.inverseRelationship = owner
            owner.inverseRelationship = toMany
            return (toMany, owner)
        }

        let (bookmarks, bookmarkOwner) = ownedRelationship("bookmarks", destination: bookmark, inverse: "document")
        let (annotations, annotationOwner) = ownedRelationship("annotations", destination: annotation, inverse: "document")
        let (preparedChunks, chunkOwner) = ownedRelationship("preparedChunks", destination: chunk, inverse: "document")

        var documentProperties = document.properties
        let audioOptIn = NSAttributeDescription()
        audioOptIn.name = "audioOptInAt"
        audioOptIn.attributeType = .dateAttributeType
        audioOptIn.isOptional = true
        documentProperties.append(audioOptIn)
        documentProperties.append(contentsOf: [bookmarks, annotations, preparedChunks])
        document.properties = documentProperties

        bookmark.properties = [
            attribute("id", .UUIDAttributeType),
            attribute("createdAt", .dateAttributeType),
            attribute("sectionIndex", .integer64AttributeType, defaultValue: 0),
            attribute("sectionTitle", .stringAttributeType, optional: true),
            attribute("paragraphID", .UUIDAttributeType),
            attribute("blockIndex", .integer64AttributeType, defaultValue: 0),
            attribute("label", .stringAttributeType, optional: true),
            bookmarkOwner,
        ]
        annotation.properties = [
            attribute("id", .UUIDAttributeType),
            attribute("createdAt", .dateAttributeType),
            attribute("updatedAt", .dateAttributeType),
            attribute("sectionIndex", .integer64AttributeType, defaultValue: 0),
            attribute("paragraphID", .UUIDAttributeType),
            attribute("rangeLocation", .integer64AttributeType, defaultValue: 0),
            attribute("rangeLength", .integer64AttributeType, defaultValue: 0),
            attribute("quotedText", .stringAttributeType, defaultValue: ""),
            attribute("noteText", .stringAttributeType, optional: true),
            annotationOwner,
        ]
        chunk.properties = [
            attribute("id", .UUIDAttributeType),
            attribute("chunkIndex", .integer64AttributeType, defaultValue: 0),
            attribute("digestHex", .stringAttributeType, defaultValue: ""),
            attribute("stateRaw", .stringAttributeType, defaultValue: PreparedAudioChunk.State.pending.rawValue),
            attribute("byteCount", .integer64AttributeType, defaultValue: 0),
            attribute("errorText", .stringAttributeType, optional: true),
            attribute("updatedAt", .dateAttributeType, optional: true),
            chunkOwner,
        ]

        model.entities = [document, paragraph, review, bookmark, annotation, chunk]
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
