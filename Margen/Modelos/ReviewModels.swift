import CoreData
import Foundation

/// One paragraph of a reader-selected section sent for **Repaso** generation.
struct ReviewRequestParagraph: Codable, Hashable, Sendable {
    let id: UUID
    let text: String
}

/// A validated, locally stored review question. The correct answer stays on
/// the device; only the generated text and citations come from the server.
struct ReviewQuestion: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let prompt: String
    let options: [String]
    let correctIndex: Int
    let sourceParagraphID: UUID
    let sourceQuote: String
    let explanation: String?
}

struct ReviewQuestionResponse: Decodable, Sendable {
    let prompt: String
    let options: [String]
    let correctIndex: Int
    let sourceParagraphId: UUID
    let sourceQuote: String
    let explanation: String?

    enum CodingKeys: String, CodingKey {
        case prompt, options, correctIndex, sourceQuote, explanation
        case sourceParagraphId
    }
}

struct ReviewResponse: Decodable, Sendable {
    let questions: [ReviewQuestionResponse]
}

enum ReviewPayloadCodec {
    static func encodeQuestions(_ questions: [ReviewQuestion]) throws -> Data {
        try JSONEncoder().encode(questions)
    }

    static func decodeQuestions(_ data: Data) -> [ReviewQuestion] {
        (try? JSONDecoder().decode([ReviewQuestion].self, from: data)) ?? []
    }

    static func encodeAnswers(_ answers: [Int?]) throws -> Data {
        try JSONEncoder().encode(answers)
    }

    static func decodeAnswers(_ data: Data?) -> [Int?] {
        guard let data else { return [] }
        return (try? JSONDecoder().decode([Int?].self, from: data)) ?? []
    }
}

/// Shuffles each question's option–answer pairs uniformly on the device, so
/// the correct answer does not predictably sit in the position the generator
/// was told to use. The shuffled order is what gets persisted: rendering,
/// reopening, and local scoring all read the stored `correctIndex`, so they
/// always agree. Saved attempts are never re-shuffled.
enum ReviewOptionShuffler {
    /// Uniform Fisher–Yates over the option positions of every question.
    static func shuffle<G: RandomNumberGenerator>(
        _ questions: [ReviewQuestion],
        using generator: inout G
    ) -> [ReviewQuestion] {
        questions.map { question in
            var order = Array(question.options.indices)
            // Fisher–Yates: position i draws uniformly from 0...i, so every
            // permutation of the options is equally likely.
            for i in order.indices.reversed() {
                let j = Int.random(in: 0...i, using: &generator)
                order.swapAt(i, j)
            }
            let options = order.map { question.options[$0] }
            guard let correct = order.firstIndex(of: question.correctIndex) else {
                return question
            }
            return ReviewQuestion(
                id: question.id,
                prompt: question.prompt,
                options: options,
                correctIndex: correct,
                sourceParagraphID: question.sourceParagraphID,
                sourceQuote: question.sourceQuote,
                explanation: question.explanation
            )
        }
    }

    static func shuffle(_ questions: [ReviewQuestion]) -> [ReviewQuestion] {
        var generator = SystemRandomNumberGenerator()
        return shuffle(questions, using: &generator)
    }
}

enum ReviewValidationError: LocalizedError, Equatable {
    case wrongQuestionCount
    case emptyQuestion
    case invalidOptions
    case invalidCorrectIndex
    case duplicateOptions
    case foreignParagraph
    case quoteNotInSource
    case duplicatePrompt
    case unreadablePayload

    var errorDescription: String? {
        switch self {
        case .wrongQuestionCount: "El repaso no trajo exactamente tres preguntas. Inténtalo de nuevo."
        case .emptyQuestion: "Una de las preguntas llegó incompleta. Inténtalo de nuevo."
        case .invalidOptions: "Una pregunta no tiene alternativas válidas. Inténtalo de nuevo."
        case .invalidCorrectIndex: "Una pregunta no indica una respuesta correcta válida. Inténtalo de nuevo."
        case .duplicateOptions: "Una pregunta repite alternativas. Inténtalo de nuevo."
        case .foreignParagraph: "El repaso citó un párrafo fuera de la sección. Inténtalo de nuevo."
        case .quoteNotInSource: "El repaso citó texto que no aparece en la sección. Inténtalo de nuevo."
        case .duplicatePrompt: "El repaso repitió una pregunta. Inténtalo de nuevo."
        case .unreadablePayload: "El repaso guardado no se puede leer."
        }
    }
}

enum ReviewValidator {
    static let questionCount = 3

    /// Validates a generated review against the exact section that was sent.
    /// Every source paragraph and quote must belong to that bounded section.
    static func validate(
        _ response: ReviewResponse,
        section: [ReviewRequestParagraph]
    ) throws -> [ReviewQuestion] {
        guard response.questions.count == questionCount else {
            throw ReviewValidationError.wrongQuestionCount
        }

        let sources = Dictionary(uniqueKeysWithValues: section.map { ($0.id, $0.text) })
        var seenPrompts = Set<String>()
        var questions: [ReviewQuestion] = []

        for question in response.questions {
            let prompt = normalize(question.prompt)
            guard !prompt.isEmpty else { throw ReviewValidationError.emptyQuestion }
            guard !seenPrompts.contains(prompt) else { throw ReviewValidationError.duplicatePrompt }
            seenPrompts.insert(prompt)

            guard (2...5).contains(question.options.count) else {
                throw ReviewValidationError.invalidOptions
            }
            let options = question.options.map(normalize)
            guard options.allSatisfy({ !$0.isEmpty }) else {
                throw ReviewValidationError.invalidOptions
            }
            guard Set(options.map { $0.lowercased() }).count == options.count else {
                throw ReviewValidationError.duplicateOptions
            }
            guard question.options.indices.contains(question.correctIndex) else {
                throw ReviewValidationError.invalidCorrectIndex
            }

            guard let source = sources[question.sourceParagraphId] else {
                throw ReviewValidationError.foreignParagraph
            }
            let quote = normalize(question.sourceQuote)
            guard quote.count >= 4, normalize(source).contains(quote) else {
                throw ReviewValidationError.quoteNotInSource
            }

            questions.append(ReviewQuestion(
                id: UUID(),
                prompt: question.prompt.trimmingCharacters(in: .whitespacesAndNewlines),
                options: question.options.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) },
                correctIndex: question.correctIndex,
                sourceParagraphID: question.sourceParagraphId,
                sourceQuote: question.sourceQuote.trimmingCharacters(in: .whitespacesAndNewlines),
                explanation: question.explanation?.trimmingCharacters(in: .whitespacesAndNewlines)
            ))
        }
        return questions
    }

    static func normalize(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

/// Re-checks a saved review against the store before showing routes back to
/// paragraphs. This prevents a stored or foreign result from linking outside
/// its own document and section.
enum SavedReviewValidator {
    static func validate(
        questions: [ReviewQuestion],
        document: ReadingDocument,
        sectionIndex: Int64,
        context: NSManagedObjectContext
    ) -> Bool {
        guard questions.count == ReviewValidator.questionCount else { return false }
        let ids = Set(questions.map(\.sourceParagraphID))

        let request = NSFetchRequest<ReadingParagraph>(entityName: "ReadingParagraph")
        request.predicate = NSPredicate(
            format: "document == %@ AND sectionIndex == %lld AND id IN %@",
            document,
            sectionIndex,
            Array(ids)
        )
        guard let paragraphs = try? context.fetch(request),
              Set(paragraphs.map(\.id)) == ids
        else { return false }

        let texts = Dictionary(uniqueKeysWithValues: paragraphs.map { ($0.id, $0.text) })
        for question in questions {
            let quote = ReviewValidator.normalize(question.sourceQuote)
            guard question.options.indices.contains(question.correctIndex), !quote.isEmpty,
                  let text = texts[question.sourceParagraphID],
                  ReviewValidator.normalize(text).contains(quote)
            else { return false }
        }
        return true
    }
}

/// Compares number tokens between the original paragraph and a Claro rewrite.
/// A changed number appears as both an omission and an addition, which is what
/// the reader needs to see before trusting the rewrite.
struct NumberAudit: Equatable, Sendable {
    let added: [String]
    let removed: [String]

    var hasChanges: Bool { !added.isEmpty || !removed.isEmpty }

    var message: String? {
        guard hasChanges else { return nil }
        var parts: [String] = []
        if !added.isEmpty {
            parts.append("añade \(list(added))")
        }
        if !removed.isEmpty {
            parts.append("omite \(list(removed))")
        }
        return "La versión Claro \(parts.joined(separator: " y ")). Compara las dos versiones antes de continuar."
    }

    private func list(_ values: [String]) -> String {
        values.count == 1 ? values[0] : values.joined(separator: ", ")
    }

    static func compare(original: String, rewrite: String) -> NumberAudit {
        let source = numbers(in: original)
        var remaining = numbers(in: rewrite)
        var removed: [String] = []
        for number in source {
            if let index = remaining.firstIndex(of: number) {
                remaining.remove(at: index)
            } else {
                removed.append(number)
            }
        }
        return NumberAudit(added: remaining, removed: removed)
    }

    static func numbers(in text: String) -> [String] {
        guard let expression = try? NSRegularExpression(pattern: #"\d+(?:[.,]\d+)*"#) else {
            return []
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return expression.matches(in: text, range: range).compactMap { match in
            Range(match.range, in: text).map { String(text[$0]) }
        }
    }
}
