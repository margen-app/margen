import CoreData
import XCTest
@testable import Margen

final class ReviewAndAPITests: XCTestCase {
    func testNumberAuditFlagsAddedAndRemovedNumbers() {
        let audit = NumberAudit.compare(
            original: "Hay 3 grados y 2 litros.",
            rewrite: "Hay 5 grados y 2 litros."
        )
        XCTAssertEqual(audit.added, ["5"])
        XCTAssertEqual(audit.removed, ["3"])
        XCTAssertTrue(audit.hasChanges)
        XCTAssertNotNil(audit.message)

        let same = NumberAudit.compare(
            original: "Hay 3 grados y 2 litros.",
            rewrite: "Siguen 3 grados y 2 litros."
        )
        XCTAssertFalse(same.hasChanges)
        XCTAssertNil(same.message)
    }

    func testSpeechChunkerKeepsEveryWordUnderTheLimit() {
        let sentence = "Este párrafo es largo y debe dividirse en fragmentos consecutivos sin perder palabras ni cifras como 2026. "
        let text = String(repeating: sentence, count: 40)
        let chunks = SpeechChunker.chunks(text)
        XCTAssertGreaterThan(chunks.count, 1)
        XCTAssertTrue(chunks.allSatisfy { $0.count <= SpeechChunker.deepgramLimit })
        XCTAssertEqual(
            chunks.joined(separator: " ").split(whereSeparator: { $0.isWhitespace }),
            text.split(whereSeparator: { $0.isWhitespace })
        )

        let multibyte = String(repeating: "👩🏾‍🔬", count: 1_000)
        let multibyteChunks = SpeechChunker.chunks(multibyte)
        XCTAssertGreaterThan(multibyteChunks.count, 1)
        XCTAssertTrue(multibyteChunks.allSatisfy { $0.utf16.count <= SpeechChunker.deepgramLimit })
        XCTAssertEqual(multibyteChunks.joined(), multibyte)
    }

    func testReviewValidatorAcceptsGroundedQuestionsAndRejectsInvalidOnes() throws {
        let first = UUID()
        let second = UUID()
        let section = [
            ReviewRequestParagraph(id: first, text: "La fotosíntesis convierte la luz en energía química."),
            ReviewRequestParagraph(id: second, text: "El oxígeno se libera durante el proceso."),
        ]
        let valid = reviewResponse(first: first)
        let questions = try ReviewValidator.validate(valid, section: section)
        XCTAssertEqual(questions.count, 3)
        XCTAssertEqual(questions[0].sourceParagraphID, first)

        XCTAssertThrowsError(try ReviewValidator.validate(reviewResponse(first: UUID()), section: section)) {
            XCTAssertEqual($0 as? ReviewValidationError, .foreignParagraph)
        }

        var wrongQuote = valid.questions
        wrongQuote[0] = ReviewQuestionResponse(
            prompt: wrongQuote[0].prompt,
            options: wrongQuote[0].options,
            correctIndex: 0,
            sourceParagraphId: first,
            sourceQuote: "Una cita que no existe",
            explanation: nil
        )
        XCTAssertThrowsError(try ReviewValidator.validate(ReviewResponse(questions: wrongQuote), section: section)) {
            XCTAssertEqual($0 as? ReviewValidationError, .quoteNotInSource)
        }

        var short = reviewResponse(first: first)
        short = ReviewResponse(questions: Array(short.questions.prefix(2)))
        XCTAssertThrowsError(try ReviewValidator.validate(short, section: section)) {
            XCTAssertEqual($0 as? ReviewValidationError, .wrongQuestionCount)
        }

        var duplicate = reviewResponse(first: first)
        var question = duplicate.questions[0]
        question = ReviewQuestionResponse(
            prompt: question.prompt,
            options: ["Sí", "Sí", "No", "Tal vez"],
            correctIndex: 0,
            sourceParagraphId: first,
            sourceQuote: "La fotosíntesis convierte la luz",
            explanation: nil
        )
        duplicate = ReviewResponse(questions: [question] + Array(duplicate.questions.dropFirst()))
        XCTAssertThrowsError(try ReviewValidator.validate(duplicate, section: section)) {
            XCTAssertEqual($0 as? ReviewValidationError, .duplicateOptions)
        }

        var badIndex = reviewResponse(first: first)
        badIndex = ReviewResponse(questions: [
            ReviewQuestionResponse(
                prompt: "Índice inválido",
                options: ["A", "B"],
                correctIndex: 9,
                sourceParagraphId: first,
                sourceQuote: "La fotosíntesis convierte la luz",
                explanation: nil
            ),
        ] + Array(badIndex.questions.dropFirst()))
        XCTAssertThrowsError(try ReviewValidator.validate(badIndex, section: section)) {
            XCTAssertEqual($0 as? ReviewValidationError, .invalidCorrectIndex)
        }
    }

    func testReaderAPISendsOnlyTheRequestedPassageAndExplanation() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        let paragraph = "Párrafo con 7 ideas."
        let first = UUID()
        let second = UUID()
        let section = [
            ReviewRequestParagraph(id: first, text: "La célula usa energía."),
            ReviewRequestParagraph(id: second, text: "La respiración libera energía."),
        ]
        StubURLProtocol.reset { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            switch request.url!.path {
            case "/v1/claro":
                return (response, Data(#"{"text":"Una versión clara."}"#.utf8))
            case "/v1/pista":
                return (response, Data(#"{"hint":"Busca la relación."}"#.utf8))
            case "/v1/explica":
                return (response, Data(#"{"strengths":["Bien"],"gaps":[],"citations":[{"quote":"7 ideas","verified":true}]}"#.utf8))
            case "/v1/repaso":
                let body = String(data: try! JSONSerialization.data(withJSONObject: [
                    "questions": (0..<3).map { index in
                        [
                            "prompt": "Pregunta \(index)",
                            "options": ["A", "B", "C", "D"],
                            "correctIndex": 0,
                            "sourceParagraphId": first.uuidString.lowercased(),
                            "sourceQuote": "La célula usa energía",
                            "explanation": "Cita del párrafo.",
                        ]
                    },
                ]), encoding: .utf8)!
                return (response, Data(body.utf8))
            default:
                return (response, Data("{}".utf8))
            }
        }

        let api = ReaderAPI(configuredURL: "https://margen.example", session: session)
        let clarified = try await api.clarify(paragraph)
        XCTAssertEqual(clarified, "Una versión clara.")
        let hint = try await api.hint(paragraph)
        XCTAssertEqual(hint, "Busca la relación.")
        let feedback = try await api.explain(paragraph: paragraph, explanation: "Mi explicación.")
        XCTAssertEqual(feedback.strengths, ["Bien"])
        XCTAssertEqual(feedback.citations, ["7 ideas"])
        let questions = try await api.review(title: "Sección", paragraphs: section)
        XCTAssertEqual(questions.count, 3)

        let bodies = StubURLProtocol.requests.map { request -> [String: String] in
            let data = StubURLProtocol.body(of: request)
            return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
        }
        XCTAssertEqual(Set(bodies[0].keys), ["paragraph"])
        XCTAssertEqual(bodies[0]["paragraph"], paragraph)
        XCTAssertEqual(Set(bodies[1].keys), ["paragraph"])
        XCTAssertEqual(Set(bodies[2].keys), ["paragraph", "explanation"])
        XCTAssertEqual(bodies[2]["explanation"], "Mi explicación.")
        XCTAssertEqual(bodies[2]["paragraph"], paragraph)
        XCTAssertEqual(StubURLProtocol.requests[3].url?.path, "/v1/repaso")
    }

    func testReaderAPIMapsInsufficientTextAndRejectsForeignReview() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        StubURLProtocol.reset { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 422,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(#"{"error":"La sección es demasiado corta.","code":"insufficient_text"}"#.utf8))
        }
        let api = ReaderAPI(configuredURL: "https://margen.example", session: session)
        do {
            _ = try await api.review(
                title: "Corta",
                paragraphs: [ReviewRequestParagraph(id: UUID(), text: "Muy corto.")]
            )
            XCTFail("Expected insufficient text.")
        } catch {
            XCTAssertEqual(error as? ReaderAPIError, .insufficientText)
        }

        StubURLProtocol.reset { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            let body = """
            {"questions":[
              {"prompt":"Uno","options":["A","B"],"correctIndex":0,"sourceParagraphId":"\(UUID().uuidString.lowercased())","sourceQuote":"No existe","explanation":null},
              {"prompt":"Dos","options":["A","B"],"correctIndex":0,"sourceParagraphId":"\(UUID().uuidString.lowercased())","sourceQuote":"No existe","explanation":null},
              {"prompt":"Tres","options":["A","B"],"correctIndex":0,"sourceParagraphId":"\(UUID().uuidString.lowercased())","sourceQuote":"No existe","explanation":null}
            ]}
            """
            return (response, Data(body.utf8))
        }
        do {
            _ = try await api.review(
                title: "Sección",
                paragraphs: [
                    ReviewRequestParagraph(id: UUID(), text: "La célula usa energía."),
                    ReviewRequestParagraph(id: UUID(), text: "La célula respira."),
                ]
            )
            XCTFail("Expected a foreign source rejection.")
        } catch {
            guard let apiError = error as? ReaderAPIError else {
                return XCTFail("Unexpected error \(error)")
            }
            if case .server = apiError { } else {
                XCTFail("Expected server validation error, got \(apiError)")
            }
        }
    }

    func testReaderAPIPropagatesNetworkFailure() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        StubURLProtocol.reset { _ in
            throw URLError(.timedOut)
        }
        let api = ReaderAPI(configuredURL: "https://margen.example", session: session)
        do {
            _ = try await api.clarify("Texto.")
            XCTFail("Expected failure.")
        } catch {
            XCTAssertNotNil(error)
        }
    }

    func testSpeechSendsOnlyParagraphAndLanguage() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        StubURLProtocol.reset { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "audio/mpeg"]
            )!
            return (response, Data([0x49, 0x44, 0x33]))
        }
        let api = ReaderAPI(configuredURL: "https://margen.example", session: session)
        let audio = try await api.speech("Solo este párrafo.", language: "es")
        XCTAssertEqual(audio, Data([0x49, 0x44, 0x33]))
        let body = try JSONDecoder().decode([String: String].self, from: StubURLProtocol.body(of: StubURLProtocol.requests[0]))
        XCTAssertEqual(Set(body.keys), ["paragraph", "language"])
        XCTAssertEqual(body["paragraph"], "Solo este párrafo.")
        XCTAssertEqual(body["language"], "es")
    }

    @MainActor
    func testSavedReviewSurvivesReopenAndRejectsForeignParagraphs() async throws {
        let directory = try temporaryDirectory()
        let storeURL = directory.appendingPathComponent("Margen.sqlite")
        let documentID = UUID()
        let firstID = UUID()
        let secondID = UUID()
        let questions = try ReviewValidator.validate(
            reviewResponse(first: firstID),
            section: [
                ReviewRequestParagraph(id: firstID, text: "La fotosíntesis convierte la luz en energía química."),
                ReviewRequestParagraph(id: secondID, text: "El oxígeno se libera durante el proceso."),
            ]
        )

        do {
            let container = try await makeStore(storeURL: storeURL)
            let context = container.viewContext
            let document = ReadingDocument(context: context)
            document.id = documentID
            document.title = "Ciencias"
            document.importedAt = .now
            document.originalText = ""
            document.formatRaw = ReadingFormat.txt.rawValue
            document.importStateRaw = ImportState.ready.rawValue
            for (index, text) in ["La fotosíntesis convierte la luz en energía química.", "El oxígeno se libera durante el proceso."].enumerated() {
                let paragraph = ReadingParagraph(context: context)
                paragraph.id = [firstID, secondID][index]
                paragraph.position = Int64(index)
                paragraph.text = text
                paragraph.sectionIndex = 0
                paragraph.sectionTitle = "Ciencias"
                paragraph.document = document
            }
            let session = ReviewSession(context: context)
            session.id = UUID()
            session.createdAt = .now
            session.sectionIndex = 0
            session.sectionTitle = "Ciencias"
            session.firstParagraphID = firstID
            session.lastParagraphID = secondID
            session.questionsData = try ReviewPayloadCodec.encodeQuestions(questions)
            session.answersData = try ReviewPayloadCodec.encodeAnswers([0, 1, 2])
            session.completedAt = .now
            session.document = document
            try context.save()
            try removeStores(from: container)
        }

        let reopened = try await makeStore(storeURL: storeURL)
        let context = reopened.viewContext
        let request = NSFetchRequest<ReviewSession>(entityName: "ReviewSession")
        let session = try XCTUnwrap(context.fetch(request).first)
        XCTAssertTrue(session.isCompleted)
        XCTAssertEqual(session.questions.count, 3)
        XCTAssertEqual(session.answers, [0, 1, 2] as [Int?])
        XCTAssertEqual(session.score, 3)
        XCTAssertEqual(session.document?.id, Optional(documentID))

        let model = RepasoViewModel()
        model.start(context: context, documentID: documentID, currentParagraphID: secondID, client: ReaderAPI())
        model.open(session)
        XCTAssertEqual(model.phase, .results)
        model.retryQuestions()
        XCTAssertEqual(model.phase, .quiz)
        XCTAssertEqual(session.score, 3)
        XCTAssertTrue(session.isCompleted)

        let documentRequest = NSFetchRequest<ReadingDocument>(entityName: "ReadingDocument")
        let document = try XCTUnwrap(context.fetch(documentRequest).first)
        let stored = session.questions
        XCTAssertTrue(SavedReviewValidator.validate(
            questions: stored,
            document: document,
            sectionIndex: session.sectionIndex,
            context: context
        ))

        let foreignID = UUID()
        let foreignQuestion = ReviewQuestion(
            id: UUID(),
            prompt: "Extraña",
            options: ["A", "B"],
            correctIndex: 0,
            sourceParagraphID: foreignID,
            sourceQuote: "La fotosíntesis convierte la luz",
            explanation: nil
        )
        XCTAssertFalse(SavedReviewValidator.validate(
            questions: [foreignQuestion] + Array(stored.dropFirst()),
            document: document,
            sectionIndex: session.sectionIndex,
            context: context
        ))
        XCTAssertFalse(SavedReviewValidator.validate(
            questions: stored,
            document: document,
            sectionIndex: 99,
            context: context
        ))
    }

    // MARK: - Helpers

    private func reviewResponse(first: UUID) -> ReviewResponse {
        ReviewResponse(questions: (0..<3).map { index in
            ReviewQuestionResponse(
                prompt: "Pregunta \(index)",
                options: ["A", "B", "C", "D"],
                correctIndex: index,
                sourceParagraphId: first,
                sourceQuote: "La fotosíntesis convierte la luz",
                explanation: "La cita está en el párrafo."
            )
        })
    }

    @MainActor
    private func makeStore(storeURL: URL? = nil) async throws -> NSPersistentContainer {
        let container = Persistence.makeContainer(storeURL: storeURL)
        try await Persistence.load(container)
        container.viewContext.automaticallyMergesChangesFromParent = true
        return container
    }

    private func removeStores(from container: NSPersistentContainer) throws {
        let coordinator = container.persistentStoreCoordinator
        for store in coordinator.persistentStores {
            try coordinator.remove(store)
        }
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }
}

private final class StubURLProtocol: URLProtocol {
    typealias Handler = (URLRequest) throws -> (HTTPURLResponse, Data)
    private static let lock = NSLock()
    private static var handler: Handler?
    private(set) static var requests: [URLRequest] = []

    static func reset(_ handler: @escaping Handler) {
        lock.lock()
        self.handler = handler
        requests = []
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lock.lock()
        Self.requests.append(request)
        let handler = Self.handler
        Self.lock.unlock()

        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}

    static func body(of request: URLRequest) -> Data {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return Data() }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var bytes = [UInt8](repeating: 0, count: 1_024)
        while true {
            let count = stream.read(&bytes, maxLength: bytes.count)
            if count <= 0 { break }
            data.append(contentsOf: bytes.prefix(count))
        }
        return data
    }
}
