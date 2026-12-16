import Combine
import Foundation
import Security

/// Supabase project configuration. The URL and the publishable (anon) key are
/// public client values; they come from build settings so no secret is stored
/// in source. The service-role key never reaches the app.
struct SupabaseAuthConfiguration: Equatable {
    let projectURL: URL
    let apiKey: String

    static func fromBundle(_ bundle: Bundle = .main) -> SupabaseAuthConfiguration? {
        guard let rawURL = bundle.object(forInfoDictionaryKey: "MargenSupabaseURL") as? String,
              let rawKey = bundle.object(forInfoDictionaryKey: "MargenSupabaseAnonKey") as? String
        else { return nil }
        let url = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !url.isEmpty, !key.isEmpty,
              let projectURL = URL(string: url), projectURL.scheme == "https"
        else { return nil }
        return SupabaseAuthConfiguration(projectURL: projectURL, apiKey: key)
    }
}

struct SupabaseAuthUser: Codable, Equatable, Sendable {
    let id: String
    let email: String?
    let username: String?
}

struct SupabaseAuthSession: Codable, Equatable, Sendable {
    let accessToken: String
    let refreshToken: String
    let expiresAt: Date
    let user: SupabaseAuthUser

    var userID: UUID? { UUID(uuidString: user.id) }
}

enum SupabaseSignUpOutcome: Equatable {
    case signedIn(SupabaseAuthSession)
    /// The project requires email confirmation, so no session exists yet.
    case confirmationRequired
}

enum SupabaseAuthError: LocalizedError, Equatable {
    case notConfigured
    case credentials
    case emailNotConfirmed
    case weakPassword
    case rateLimited
    case offline
    case storage
    case server(String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            "Configura Supabase Auth en la app para usar una cuenta. Puedes seguir leyendo como invitado."
        case .credentials:
            "El correo o la contraseña no coinciden."
        case .emailNotConfirmed:
            "Revisa tu correo y confirma la cuenta para iniciar sesión."
        case .weakPassword:
            "Usa una contraseña de al menos 6 caracteres."
        case .rateLimited:
            "Demasiados intentos seguidos. Espera un momento y vuelve a probar."
        case .offline:
            "No hay conexión. Puedes seguir leyendo como invitado y volver a intentarlo después."
        case .storage:
            "No se pudo guardar la sesión de forma segura en este iPhone."
        case let .server(message):
            message
        case .invalidResponse:
            "El servicio de cuentas devolvió una respuesta inesperada. Inténtalo de nuevo."
        }
    }
}

/// Session storage abstraction: the app uses the iOS Keychain, and tests use
/// an in-memory implementation.
protocol SupabaseSessionStoring: AnyObject {
    func load() -> SupabaseAuthSession?
    func save(_ session: SupabaseAuthSession) throws
    func clear()
}

final class KeychainSessionStorage: SupabaseSessionStoring {
    private let service: String
    private let account = "session"

    init(service: String = "app.margen.supabase.auth") {
        self.service = service
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    func load() -> SupabaseAuthSession? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data
        else { return nil }
        return try? JSONDecoder().decode(SupabaseAuthSession.self, from: data)
    }

    func save(_ session: SupabaseAuthSession) throws {
        guard let data = try? JSONEncoder().encode(session) else {
            throw SupabaseAuthError.storage
        }
        _ = SecItemDelete(baseQuery as CFDictionary)
        var attributes = baseQuery
        attributes[kSecValueData as String] = data
        // Available after the first unlock, and never copied to another
        // device through an encrypted backup restore.
        attributes[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(attributes as CFDictionary, nil)
        guard status == errSecSuccess else { throw SupabaseAuthError.storage }
    }

    func clear() {
        _ = SecItemDelete(baseQuery as CFDictionary)
    }
}

/// Whether the app can currently attach provider spend or analytics to a
/// signed-in account. The provider routes keep working when this returns nil.
@MainActor
enum AccountSession {
    static var accessTokenProvider: (@MainActor () async -> String?)?
    /// Local statistics consent for the signed-in account. A provider request
    /// may only use it to *restrict* attribution (`denied`); the app never
    /// asserts a grant, so this signal can never enable attribution on its own.
    static var analyticsConsentProvider: (@MainActor () async -> Bool?)?

    static func currentAccessToken() async -> String? {
        guard let accessTokenProvider else { return nil }
        return await accessTokenProvider()
    }

    /// `false` means the reader has consent off locally; `true` or `nil` carries
    /// no instruction to the server.
    static func currentAnalyticsConsent() async -> Bool? {
        guard let analyticsConsentProvider else { return nil }
        return await analyticsConsentProvider()
    }
}

/// Email/password Supabase Auth client over the documented Auth REST API,
/// with the session persisted in the Keychain. It avoids a new UI or SDK
/// dependency in the UIKit target while keeping the Supabase contract
/// (sign-up, password grant, refresh-token grant, logout).
@MainActor
final class SupabaseAuthController: ObservableObject {
    @Published private(set) var session: SupabaseAuthSession?
    @Published private(set) var isRestoring = false

    let configuration: SupabaseAuthConfiguration?
    private let storage: SupabaseSessionStoring
    private let urlSession: URLSession
    private var refreshTask: Task<SupabaseAuthSession?, Never>?

    init(
        configuration: SupabaseAuthConfiguration? = SupabaseAuthConfiguration.fromBundle(),
        storage: SupabaseSessionStoring = KeychainSessionStorage(),
        urlSession: URLSession = .shared
    ) {
        self.configuration = configuration
        self.storage = storage
        self.urlSession = urlSession
    }

    var isConfigured: Bool { configuration != nil }
    var isSignedIn: Bool { session != nil }
    var userID: UUID? { session?.userID }

    /// Reads the stored session and refreshes it when it is close to expiring.
    /// Restoring never blocks local reading: callers treat it as best effort.
    func restore() async {
        guard let stored = storage.load() else { return }
        session = stored
        if stored.expiresAt.timeIntervalSinceNow < 60 {
            _ = await refreshedSession()
        }
    }

    func signUp(email: String, password: String, username: String?) async throws -> SupabaseSignUpOutcome {
        let email = try validatedEmail(email)
        let password = try validatedPassword(password)
        var payload: [String: Any] = ["email": email, "password": password]
        let trimmedUsername = username?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmedUsername.isEmpty {
            guard Self.isValidUsername(trimmedUsername) else {
                throw SupabaseAuthError.server("Usa un nombre de 2 a 32 caracteres, sin símbolos raros.")
            }
            payload["data"] = ["username": trimmedUsername]
        }
        let data = try await send(
            path: "signup",
            body: try JSONSerialization.data(withJSONObject: payload)
        )
        let response = try decode(TokenPayload.self, from: data)
        guard let parsed = makeSession(from: response) else {
            return .confirmationRequired
        }
        apply(parsed)
        return .signedIn(parsed)
    }

    func signIn(email: String, password: String) async throws {
        let email = try validatedEmail(email)
        let password = try validatedPassword(password)
        let data = try await send(
            path: "token",
            query: [URLQueryItem(name: "grant_type", value: "password")],
            body: try JSONSerialization.data(withJSONObject: ["email": email, "password": password])
        )
        let response = try decode(TokenPayload.self, from: data)
        guard let parsed = makeSession(from: response) else {
            throw SupabaseAuthError.invalidResponse
        }
        apply(parsed)
    }

    func signOut() async {
        if let session {
            // Best effort: a local sign-out must work offline too.
            let body = try? JSONSerialization.data(withJSONObject: ["scope": "local"])
            _ = try? await send(path: "logout", body: body, accessToken: session.accessToken)
        }
        refreshTask?.cancel()
        refreshTask = nil
        storage.clear()
        session = nil
    }

    /// Returns a usable access token, refreshing it when it expires within a
    /// minute. Nil means the account cannot currently be used; local reading
    /// is unaffected.
    func validAccessToken() async -> String? {
        guard let session else { return nil }
        if session.expiresAt.timeIntervalSinceNow > 60 {
            return session.accessToken
        }
        return await refreshedSession()?.accessToken
    }

    private func refreshedSession() async -> SupabaseAuthSession? {
        if let refreshTask { return await refreshTask.value }
        guard let current = session else { return nil }
        let task = Task { [weak self] () -> SupabaseAuthSession? in
            guard let self else { return nil }
            do {
                let data = try await self.send(
                    path: "token",
                    query: [URLQueryItem(name: "grant_type", value: "refresh_token")],
                    body: try JSONSerialization.data(withJSONObject: ["refresh_token": current.refreshToken])
                )
                let response = try self.decode(TokenPayload.self, from: data)
                guard let refreshed = self.makeSession(from: response) else { return nil }
                self.apply(refreshed)
                return refreshed
            } catch let error as SupabaseAuthError {
                // A rejected refresh (bad or expired credentials) ends the
                // local session. A network or server outage keeps it so the
                // reader can recover when connectivity returns.
                switch error {
                case .credentials, .emailNotConfirmed, .invalidResponse:
                    if self.session?.refreshToken == current.refreshToken {
                        self.storage.clear()
                        self.session = nil
                    }
                default:
                    break
                }
                return nil
            } catch {
                return nil
            }
        }
        refreshTask = task
        let result = await task.value
        refreshTask = nil
        return result
    }

    private func apply(_ session: SupabaseAuthSession) {
        do {
            try storage.save(session)
            self.session = session
        } catch {
            // The account still works for this launch even if the Keychain is
            // unavailable; the next launch will ask to sign in again.
            self.session = session
        }
    }

    private func validatedEmail(_ value: String) throws -> String {
        let email = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard email.contains("@"), email.count <= 254, !email.contains(" ") else {
            throw SupabaseAuthError.server("Escribe un correo válido.")
        }
        return email
    }

    private func validatedPassword(_ value: String) throws -> String {
        guard value.count >= 6, value.count <= 200 else { throw SupabaseAuthError.weakPassword }
        return value
    }

    private static func isValidUsername(_ value: String) -> Bool {
        guard (2...32).contains(value.count) else { return false }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "_.- "))
        return value.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    // MARK: - Wire format

    private struct UserMetadata: Decodable {
        let username: String?
    }

    private struct UserPayload: Decodable {
        let id: String
        let email: String?
        let userMetadata: UserMetadata?

        enum CodingKeys: String, CodingKey {
            case id
            case email
            case userMetadata = "user_metadata"
        }
    }

    private struct TokenPayload: Decodable {
        let accessToken: String?
        let refreshToken: String?
        let expiresIn: Int?
        let user: UserPayload?

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token"
            case refreshToken = "refresh_token"
            case expiresIn = "expires_in"
            case user
        }
    }

    private struct ErrorPayload: Decodable {
        let error: String?
        let errorDescription: String?
        let msg: String?
        let message: String?
        let code: String?

        enum CodingKeys: String, CodingKey {
            case error
            case errorDescription = "error_description"
            case msg
            case message
            case code
        }

        var text: String {
            [errorDescription, msg, message, error].compactMap { $0 }.first ?? ""
        }
    }

    private func makeSession(from payload: TokenPayload) -> SupabaseAuthSession? {
        guard let accessToken = payload.accessToken, !accessToken.isEmpty,
              let refreshToken = payload.refreshToken, !refreshToken.isEmpty,
              let user = payload.user
        else { return nil }
        let username = user.userMetadata?.username?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return SupabaseAuthSession(
            accessToken: accessToken,
            refreshToken: refreshToken,
            expiresAt: Date().addingTimeInterval(TimeInterval(payload.expiresIn ?? 3_600)),
            user: SupabaseAuthUser(
                id: user.id.lowercased(),
                email: user.email,
                username: username?.isEmpty == false ? username : nil
            )
        )
    }

    private func send(
        path: String,
        query: [URLQueryItem] = [],
        body: Data?,
        accessToken: String? = nil
    ) async throws -> Data {
        guard let configuration else { throw SupabaseAuthError.notConfigured }
        var components = URLComponents(
            url: configuration.projectURL.appendingPathComponent("auth/v1/\(path)"),
            resolvingAgainstBaseURL: false
        )
        if !query.isEmpty {
            components?.queryItems = query
        }
        guard let url = components?.url else { throw SupabaseAuthError.notConfigured }

        var request = URLRequest(url: url, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(configuration.apiKey, forHTTPHeaderField: "apikey")
        // Publishable keys (`sb_publishable_…`) are not JWTs, so the gateway
        // rejects them as a Bearer token with `Invalid JWT`. Auth only needs
        // `apikey` when the request does not act as a signed-in user; the
        // Authorization header carries the user's access token when there is
        // one. This keeps both publishable and legacy `anon` keys working.
        if let accessToken {
            request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = body

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: request)
        } catch {
            throw SupabaseAuthError.offline
        }
        guard let http = response as? HTTPURLResponse else {
            throw SupabaseAuthError.invalidResponse
        }
        guard (200..<300).contains(http.statusCode) else {
            throw mapError(status: http.statusCode, data: data)
        }
        return data
    }

    private func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        guard let value = try? JSONDecoder().decode(type, from: data) else {
            throw SupabaseAuthError.invalidResponse
        }
        return value
    }

    private func mapError(status: Int, data: Data) -> SupabaseAuthError {
        let payload = try? JSONDecoder().decode(ErrorPayload.self, from: data)
        let text = payload?.text.lowercased() ?? ""
        if text.contains("email not confirmed") || text.contains("not confirmed") {
            return .emailNotConfirmed
        }
        if text.contains("password") && (text.contains("least") || text.contains("weak") || text.contains("short")) {
            return .weakPassword
        }
        if status == 429 {
            return .rateLimited
        }
        if status == 400 || status == 401 {
            return .credentials
        }
        if status == 422 {
            return payload?.text.isEmpty == false
                ? .server(payload?.text ?? SupabaseAuthError.invalidResponse.localizedDescription)
                : .invalidResponse
        }
        if status >= 500 {
            return .server("El servicio de cuentas no está disponible. Puedes seguir leyendo como invitado.")
        }
        return payload?.text.isEmpty == false
            ? .server(payload?.text ?? SupabaseAuthError.invalidResponse.localizedDescription)
            : .invalidResponse
    }
}