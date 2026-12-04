import Combine
import CoreData

@objc(ReadingDocument)
final class ReadingDocument: NSManagedObject {
    @NSManaged var id: UUID
    @NSManaged var title: String
    @NSManaged var importedAt: Date
    @NSManaged var originalText: String
    @NSManaged var lastParagraphID: UUID?
    @NSManaged var paragraphs: Set<ReadingParagraph>

    var orderedParagraphs: [ReadingParagraph] {
        paragraphs.sorted { $0.position < $1.position }
    }

    var resumableParagraphID: UUID? {
        guard let lastParagraphID, containsParagraph(lastParagraphID) else { return nil }
        return lastParagraphID
    }

    func savePosition(_ id: UUID) throws {
        guard let context = managedObjectContext, lastParagraphID != id, containsParagraph(id) else { return }
        let previousPosition = lastParagraphID
        lastParagraphID = id
        do {
            try context.save()
        } catch {
            lastParagraphID = previousPosition
            throw error
        }
    }

    private func containsParagraph(_ id: UUID) -> Bool {
        paragraphs.contains { $0.id == id }
    }
}

@objc(ReadingParagraph)
final class ReadingParagraph: NSManagedObject {
    @NSManaged var id: UUID
    @NSManaged var position: Int64
    @NSManaged var text: String
}

@MainActor
final class Persistence: ObservableObject {
    @Published private(set) var context: NSManagedObjectContext?
    @Published private(set) var error: Error?

    private let container: NSPersistentContainer

    init() {
        container = NSPersistentContainer(name: "Margen", managedObjectModel: Self.makeModel())
        container.loadPersistentStores { [weak self] _, error in
            Task { @MainActor in
                guard let self else { return }
                if let error {
                    self.error = error
                } else {
                    self.context = self.container.viewContext
                }
            }
        }
    }

    static func makeModel() -> NSManagedObjectModel {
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

    private static func attribute(
        _ name: String,
        _ type: NSAttributeType,
        optional: Bool = false
    ) -> NSAttributeDescription {
        let property = NSAttributeDescription()
        property.name = name
        property.attributeType = type
        property.isOptional = optional
        return property
    }
}
