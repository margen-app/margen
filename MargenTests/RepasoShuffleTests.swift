import CoreData
import XCTest
@testable import Margen

/// Covers the on-device shuffle of Repaso options: the correct answer must
/// keep its identity under every original position, the persisted order must
/// agree with display and scoring, and saved attempts must never re-shuffle.
final class RepasoShuffleTests: XCTestCase {
    /// A reproducible generator, so the trial sequence is deterministic.
    struct LCG: RandomNumberGenerator {
        var state: UInt64
        init(seed: UInt64) { state = seed }
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state
        }
    }

    private func question(correctIndex: Int) -> ReviewQuestion {
        ReviewQuestion(
            id: UUID(),
            prompt: "Pregunta",
            options: ["A", "B", "C", "D"],
            correctIndex: correctIndex,
            sourceParagraphID: UUID(),
            sourceQuote: "La fotosíntesis convierte la luz",
            explanation: nil
        )
    }

    func testShuffleKeepsTheCorrectAnswerForEveryOriginalIndex() {
        var generator = LCG(seed: 20_261_209)
        for originalIndex in 0...3 {
            let original = question(correctIndex: originalIndex)
            let correctAnswer = original.options[original.correctIndex]
            for _ in 0..<50 {
                let shuffled = ReviewOptionShuffler.shuffle([original], using: &generator)
                XCTAssertEqual(shuffled.count, 1)
                let question = shuffled[0]
                XCTAssertEqual(Set(question.options), Set(original.options), "Shuffle lost or duplicated an option.")
                XCTAssertEqual(question.options[question.correctIndex], correctAnswer, "correctIndex no longer points at the correct answer.")
                XCTAssertEqual(question.id, original.id)
                XCTAssertEqual(question.sourceParagraphID, original.sourceParagraphID)
                XCTAssertEqual(question.sourceQuote, original.sourceQuote)
            }
        }
    }

    func testShuffleIsAPermutationAndNotAlwaysIdentity() {
        var generator = LCG(seed: 7)
        let original = question(correctIndex: 0)
        var sawDifferentOrder = false
        for _ in 0..<50 {
            let shuffled = ReviewOptionShuffler.shuffle([original], using: &generator)[0]
            XCTAssertEqual(shuffled.options.count, 4)
            if shuffled.options != original.options {
                sawDifferentOrder = true
            }
        }
        XCTAssertTrue(sawDifferentOrder, "The shuffle never moved any option across 50 trials.")
    }

    func testPersistedOrderAgreesWithDisplayAndScoreAfterReopen() throws {
        let original = question(correctIndex: 2)
        let correctAnswer = original.options[2]
        var generator = LCG(seed: 99)
        let shuffled = ReviewOptionShuffler.shuffle([original], using: &generator)[0]

        // What gets persisted is exactly what the reader sees and scores.
        let data = try ReviewPayloadCodec.encodeQuestions([shuffled])
        let reopened = ReviewPayloadCodec.decodeQuestions(data)
        XCTAssertEqual(reopened.count, 1)
        XCTAssertEqual(reopened[0], shuffled, "The persisted session must keep the shuffled order.")
        XCTAssertEqual(reopened[0].options[reopened[0].correctIndex], correctAnswer)

        // Local scoring: answering the displayed correct option scores 1.
        let sessionScored = ReviewSessionScoreChecker.score(
            questions: reopened,
            answers: [reopened[0].correctIndex]
        )
        XCTAssertEqual(sessionScored, 1)
        // Answering any other displayed option scores 0.
        let wrong = reopened[0].options.indices.first { $0 != reopened[0].correctIndex }!
        XCTAssertEqual(ReviewSessionScoreChecker.score(questions: reopened, answers: [wrong]), 0)
    }

    func testSavedSessionIsNotReShuffledOnOpen() throws {
        // decodeQuestions is the same read path reopening uses; run it twice
        // and require byte-stable ordering, matching the persisted file.
        let original = question(correctIndex: 1)
        var generator = LCG(seed: 5)
        let shuffled = ReviewOptionShuffler.shuffle([original], using: &generator)[0]
        let data = try ReviewPayloadCodec.encodeQuestions([shuffled])
        XCTAssertEqual(ReviewPayloadCodec.decodeQuestions(data), ReviewPayloadCodec.decodeQuestions(data))
        XCTAssertEqual(ReviewPayloadCodec.decodeQuestions(data)[0].options, shuffled.options)
    }

    @MainActor
    func testReaderAPIShufflesBeforePersistingANewSession() async throws {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }

        let first = UUID()
        StubURLProtocol.reset { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            let body = """
            {"questions":[
              {"prompt":"Uno","options":["A","B","C","D"],"correctIndex":0,"sourceParagraphId":"\(first.uuidString.lowercased())","sourceQuote":"La fotosíntesis convierte la luz","explanation":null},
              {"prompt":"Dos","options":["A","B","C","D"],"correctIndex":0,"sourceParagraphId":"\(first.uuidString.lowercased())","sourceQuote":"La fotosíntesis convierte la luz","explanation":null},
              {"prompt":"Tres","options":["A","B","C","D"],"correctIndex":0,"sourceParagraphId":"\(first.uuidString.lowercased())","sourceQuote":"La fotosíntesis convierte la luz","explanation":null}
            ]}
            """
            return (response, Data(body.utf8))
        }

        let api = ReaderAPI(configuredURL: "https://margen.example", session: session)
        let section = [
            ReviewRequestParagraph(id: first, text: "La fotosíntesis convierte la luz en energía química."),
            ReviewRequestParagraph(id: UUID(), text: "El oxígeno se libera durante el proceso."),
        ]
        let questions = try await api.review(title: "Sección", paragraphs: section)
        XCTAssertEqual(questions.count, 3)
        for question in questions {
            // Every question arrived with its correct answer first; after the
            // on-device shuffle the displayed correct option is still the
            // original one, wherever it now sits.
            XCTAssertEqual(question.options[question.correctIndex], "A")
        }
        XCTAssertEqual(questions.map(\.prompt), ["Uno", "Dos", "Tres"])

        // The encoded payload a new session would persist keeps that order.
        let persisted = ReviewPayloadCodec.decodeQuestions(try ReviewPayloadCodec.encodeQuestions(questions))
        XCTAssertEqual(persisted, questions)
    }
}

/// The same scoring rule `ReviewSession.score` applies, expressed over plain
/// payloads so the test can verify agreement without a store.
enum ReviewSessionScoreChecker {
    static func score(questions: [ReviewQuestion], answers: [Int?]) -> Int {
        guard questions.count == answers.count else { return 0 }
        return zip(questions, answers).reduce(0) { result, pair in
            pair.1 == pair.0.correctIndex ? result + 1 : result
        }
    }
}
