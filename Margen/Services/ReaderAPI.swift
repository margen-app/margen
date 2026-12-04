import Foundation

struct ReaderAPI: Sendable {
    private struct Payload: Encodable {
        let paragraph: String
        var language: String?
    }

    private struct Clarification: Decodable {
        let text: String
    }

    private struct ServiceMessage: Decodable {
        let error: String
    }

    private struct ServiceError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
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
    private let session: URLSession

    init(
        configuredURL: String? = Bundle.main.object(forInfoDictionaryKey: "MargenAPIBaseURL") as? String,
        session: URLSession = .shared
    ) {
        self.session = session
        let url = configuredURL.flatMap { URL(string: $0) }
        if let url, let host = url.host,
           url.scheme == "https" || (url.scheme == "http" && ["localhost", "127.0.0.1"].contains(host)) {
            baseURL = url
        } else {
            baseURL = nil
        }
    }

    func clarify(_ paragraph: String) async throws -> String {
        let data = try await post("claro", payload: Payload(paragraph: paragraph), delegate: NoRedirects())
        guard let text = try? JSONDecoder().decode(Clarification.self, from: data).text,
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ServiceError(message: "El servidor no devolvió una versión clara. Inténtalo de nuevo.")
        }
        return text
    }

    func speech(_ paragraph: String, language: String) async throws -> Data {
        try await post("speech", payload: Payload(paragraph: paragraph, language: language))
    }

    private func post(
        _ path: String,
        payload: Payload,
        delegate: (any URLSessionTaskDelegate)? = nil
    ) async throws -> Data {
        guard let baseURL else {
            throw ServiceError(message: "Configura la URL del servidor de Margen.")
        }

        let url = baseURL.appendingPathComponent("v1").appendingPathComponent(path)
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await session.data(for: request, delegate: delegate)
        guard let response = response as? HTTPURLResponse else {
            throw ServiceError(message: "El servidor devolvió una respuesta inválida.")
        }
        guard (200..<300).contains(response.statusCode) else {
            let message = try? JSONDecoder().decode(ServiceMessage.self, from: data)
            throw ServiceError(message: message?.error ?? "No se pudo completar la solicitud. Inténtalo de nuevo.")
        }
        return data
    }
}
