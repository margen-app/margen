import Foundation

struct ExplanationFeedback: Sendable {
    let strengths: [String]
    let gaps: [String]
    let citations: [String]
    let discardedCitations: Int

    var isEmpty: Bool {
        strengths.isEmpty && gaps.isEmpty && citations.isEmpty
    }
}

enum ReaderAPIError: LocalizedError, Equatable {
    case notConfigured
    case invalidResponse
    case insufficientText
    case tooLong(String)
    case server(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: "Configura la URL del servidor de Margen."
        case .invalidResponse: "El servidor devolvió una respuesta incompleta. Inténtalo de nuevo."
        case .insufficientText: "La sección es demasiado corta para generar un repaso."
        case let .tooLong(message): message
        case let .server(message): message
        }
    }
}

struct ReaderAPI: Sendable {
    static let maxParagraphCharacters = 8_000
    static let maxExplanationCharacters = 4_000
    static let maxReviewParagraphs = 40
    static let maxReviewCharacters = 24_000

    private struct ParagraphPayload: Encodable {
        let paragraph: String
        var language: String? = nil
    }

    private struct ExplanationPayload: Encodable {
        let paragraph: String
        let explanation: String
    }

    private struct ReviewParagraphPayload: Encodable {
        let id: String
        let text: String
    }

    private struct ReviewPayload: Encodable {
        let title: String
        let paragraphs: [ReviewParagraphPayload]
    }

    private struct Clarification: Decodable {
        let text: String
    }

    private struct Hint: Decodable {
        let hint: String
    }

    private struct ExplanationCitation: Decodable {
        let quote: String
        let verified: Bool?
    }

    private struct Explanation: Decodable {
        let strengths: [String]
        let gaps: [String]
        let citations: [ExplanationCitation]?
    }

    private struct ServiceMessage: Decodable {
        let error: String
        let code: String?
    }

    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest
        ) async -> URLRequest? {
            nil
        }
    }

    private let baseURL: URL?
    private let token: String?
    private let session: URLSession
    /// Reads the current Supabase access token, when an account is signed in.
    /// It travels in a dedicated header so the shared MARGEN_API_TOKEN keeps
    /// its existing Authorization slot.
    private let identityToken: (@Sendable () async -> String?)?

    init(
        configuredURL: String? = Bundle.main.object(forInfoDictionaryKey: "MargenAPIBaseURL") as? String,
        token: String? = Bundle.main.object(forInfoDictionaryKey: "MargenAPIToken") as? String,
        session: URLSession = .shared,
        identityToken: (@Sendable () async -> String?)? = nil
    ) {
        self.session = session
        self.identityToken = identityToken
        let trimmedToken = token?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.token = (trimmedToken?.isEmpty == false) ? trimmedToken : nil
        let url = configuredURL.flatMap { URL(string: $0) }
        if let url, let host = url.host,
           url.scheme == "https" || (url.scheme == "http" && Self.allowsDevelopmentHTTP(host: host)) {
            baseURL = url
        } else {
            baseURL = nil
        }
    }

    private static func allowsDevelopmentHTTP(host: String) -> Bool {
        #if DEBUG
        if host.hasSuffix(".ts.net") { return true }
        #endif
        return host == "localhost" || host == "127.0.0.1"
    }

    func clarify(_ paragraph: String) async throws -> String {
        try validateParagraph(paragraph)
        let data = try await post(
            "claro",
            body: ParagraphPayload(paragraph: paragraph),
            delegate: NoRedirects()
        )
        let text = try decode(Clarification.self, from: data).text
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, text.count <= 12_000 else {
            throw ReaderAPIError.invalidResponse
        }
        return text
    }

    func hint(_ paragraph: String) async throws -> String {
        try validateParagraph(paragraph)
        let data = try await post(
            "pista",
            body: ParagraphPayload(paragraph: paragraph),
            delegate: NoRedirects()
        )
        let hint = try decode(Hint.self, from: data).hint
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !hint.isEmpty, hint.count <= 1_500 else {
            throw ReaderAPIError.invalidResponse
        }
        return hint
    }

    func explain(paragraph: String, explanation: String) async throws -> ExplanationFeedback {
        try validateParagraph(paragraph)
        let trimmed = explanation.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ReaderAPIError.tooLong("Escribe primero tu explicación.")
        }
        guard trimmed.count <= Self.maxExplanationCharacters else {
            throw ReaderAPIError.tooLong("Tu explicación es demasiado larga.")
        }

        let data = try await post(
            "explica",
            body: ExplanationPayload(paragraph: paragraph, explanation: trimmed),
            delegate: NoRedirects()
        )
        let response = try decode(Explanation.self, from: data)
        let strengths = clean(response.strengths, limit: 6)
        let gaps = clean(response.gaps, limit: 6)
        let source = ReviewValidator.normalize(paragraph)
        var citations: [String] = []
        var discarded = 0
        for citation in response.citations ?? [] {
            let quote = citation.quote.trimmingCharacters(in: .whitespacesAndNewlines)
            guard citation.verified != false,
                  quote.count >= 4,
                  source.contains(ReviewValidator.normalize(quote))
            else {
                discarded += 1
                continue
            }
            if !citations.contains(quote) { citations.append(quote) }
        }
        guard !(strengths.isEmpty && gaps.isEmpty && citations.isEmpty) else {
            throw ReaderAPIError.invalidResponse
        }
        return ExplanationFeedback(
            strengths: strengths,
            gaps: gaps,
            citations: citations,
            discardedCitations: discarded
        )
    }

    func review(title: String, paragraphs: [ReviewRequestParagraph]) async throws -> [ReviewQuestion] {
        guard !paragraphs.isEmpty else { throw ReaderAPIError.insufficientText }
        guard paragraphs.count <= Self.maxReviewParagraphs else {
            throw ReaderAPIError.tooLong("La sección tiene demasiados párrafos para un repaso.")
        }
        let characters = paragraphs.reduce(0) { $0 + $1.text.utf16.count }
        guard characters <= Self.maxReviewCharacters else {
            throw ReaderAPIError.tooLong("La sección es demasiado larga para un repaso.")
        }
        let payload = ReviewPayload(
            title: title,
            paragraphs: paragraphs.map { ReviewParagraphPayload(id: $0.id.uuidString, text: $0.text) }
        )
        let data = try await post("repaso", body: payload, delegate: NoRedirects())
        let response = try decode(ReviewResponse.self, from: data)
        do {
            // Shuffle only after strict validation: the citation and index
            // checks run on exactly what the server sent, and the shuffled
            // order is what the caller persists for the new session.
            return ReviewOptionShuffler.shuffle(
                try ReviewValidator.validate(response, section: paragraphs)
            )
        } catch {
            throw ReaderAPIError.server(error.localizedDescription)
        }
    }

    func speech(_ paragraph: String, language: String) async throws -> Data {
        guard !paragraph.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ReaderAPIError.tooLong("Selecciona un párrafo con texto.")
        }
        let data = try await post(
            "speech",
            body: ParagraphPayload(paragraph: paragraph, language: language),
            delegate: NoRedirects()
        )
        guard !data.isEmpty else { throw ReaderAPIError.invalidResponse }
        return data
    }

    private func validateParagraph(_ paragraph: String) throws {
        let trimmed = paragraph.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw ReaderAPIError.tooLong("Selecciona un párrafo con texto.")
        }
        guard trimmed.count <= Self.maxParagraphCharacters else {
            throw ReaderAPIError.tooLong("Este párrafo es demasiado largo para la ayuda en línea. Puedes seguir leyendo y escucharlo en el iPhone.")
        }
    }

    private func clean(_ values: [String], limit: Int) -> [String] {
        values
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .prefix(limit)
            .map { String($0) }
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        guard let value = try? JSONDecoder().decode(type, from: data) else {
            throw ReaderAPIError.invalidResponse
        }
        return value
    }

    private func post<Body: Encodable>(
        _ path: String,
        body: Body,
        delegate: (any URLSessionTaskDelegate)? = nil
    ) async throws -> Data {
        guard let baseURL else { throw ReaderAPIError.notConfigured }
        let url = baseURL.appendingPathComponent("v1").appendingPathComponent(path)
        var request = URLRequest(url: url, timeoutInterval: 40)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let identityToken, let accessToken = await identityToken(), !accessToken.isEmpty {
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "X-Supabase-Auth")
            // Restrictive only: a local opt-out suppresses per-account spend
            // even while the server revocation is pending. A grant is never
            // asserted here.
            if await AccountSession.currentAnalyticsConsent() == false {
                request.setValue("denied", forHTTPHeaderField: "X-Margen-Analytics-Consent")
            }
        }
        request.httpBody = try JSONEncoder().encode(body)

        let (data, response) = try await session.data(for: request, delegate: delegate)
        guard let response = response as? HTTPURLResponse else {
            throw ReaderAPIError.invalidResponse
        }
        guard (200..<300).contains(response.statusCode) else {
            let message = try? JSONDecoder().decode(ServiceMessage.self, from: data)
            if message?.code == "insufficient_text" {
                throw ReaderAPIError.insufficientText
            }
            throw ReaderAPIError.server(message?.error ?? "No se pudo completar la solicitud. Inténtalo de nuevo.")
        }
        return data
    }
}
