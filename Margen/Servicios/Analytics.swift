import Combine
import CryptoKit
import Foundation
import Network

/// The only event names and fields the backend accepts. Every value is a
/// string, integer, or enum; nothing here can carry imported text, titles,
/// paths, explanations, Repaso content, or scores.
enum AnalyticsEventName: String, Codable, CaseIterable, Sendable {
    case appActive = "app_active"
    case importFinished = "import_finished"
    case readingInterval = "reading_interval"
    case listeningInterval = "listening_interval"
    case reviewStarted = "review_started"
    case reviewCompleted = "review_completed"
    case helpShown = "help_shown"
}

enum AnalyticsValue: Codable, Equatable, Sendable {
    case string(String)
    case integer(Int)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Int.self) {
            self = .integer(value)
        } else {
            self = .string(try container.decode(String.self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case let .string(value): try container.encode(value)
        case let .integer(value): try container.encode(value)
        }
    }
}

struct AnalyticsEvent: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let name: AnalyticsEventName
    let occurredAt: Date
    /// Local routing identity, persisted with the queued event and never sent
    /// in the request body: the backend derives the account from its verified
    /// access token.
    let userID: UUID
    let fields: [String: AnalyticsValue]

    init(
        id: UUID = UUID(),
        name: AnalyticsEventName,
        occurredAt: Date = .now,
        userID: UUID,
        fields: [String: AnalyticsValue]
    ) {
        self.id = id
        self.name = name
        self.occurredAt = occurredAt
        self.userID = userID
        self.fields = fields
    }
}

/// Wire shape accepted by the backend. It intentionally omits the local
/// account identity and fixes the schema version.
struct AnalyticsEventPayload: Encodable {
    let id: String
    let type: String
    let occurredAt: Date
    let schemaVersion: Int
    let fields: [String: AnalyticsValue]

    init(_ event: AnalyticsEvent) {
        id = event.id.uuidString.lowercased()
        type = event.name.rawValue
        occurredAt = event.occurredAt
        schemaVersion = 1
        fields = event.fields
    }
}

/// Builds the whitelisted field sets. A field that is not constructed here
/// never leaves the device.
enum AnalyticsHelpAction: String, Sendable {
    case pista
    case claro
    case explica
}

enum AnalyticsEventFactory {
    private static let referenceKey: SymmetricKey = {
        let defaults = UserDefaults.standard
        let storageKey = "analytics.activityReferenceKey"
        if let data = defaults.data(forKey: storageKey), data.count == 32 {
            return SymmetricKey(data: data)
        }
        let key = SymmetricKey(size: .bits256)
        defaults.set(key.withUnsafeBytes { Data($0) }, forKey: storageKey)
        return key
    }()

    /// Link a local object within one account and installation. The key
    /// stays on the device, including for examples with a predictable UUID.
    private static func reference(_ id: UUID, account: UUID, domain: String) -> AnalyticsValue {
        let data = Data("margen-analytics:\(domain):\(account.uuidString):\(id.uuidString)".utf8)
        let digest = HMAC<SHA256>.authenticationCode(for: data, using: referenceKey)
        return .string(digest.map { String(format: "%02x", $0) }.joined())
    }

    private static let isoFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter
    }()

    static func isoString(_ date: Date) -> String {
        isoFormatter.string(from: date)
    }

    static func localDay(_ date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(pad(components.year ?? 0, 4))-\(pad(components.month ?? 0, 2))-\(pad(components.day ?? 0, 2))"
    }

    private static func pad(_ value: Int, _ width: Int) -> String {
        let text = String(value)
        return String(repeating: "0", count: max(0, width - text.count)) + text
    }

    static func appActive(userID: UUID, at date: Date = .now, timeZone: TimeZone = .current) -> AnalyticsEvent {
        AnalyticsEvent(
            name: .appActive,
            occurredAt: date,
            userID: userID,
            fields: [
                "localDate": .string(localDay(date, timeZone: timeZone)),
                "timeZone": .string(timeZone.identifier),
            ]
        )
    }

    static func importFinished(
        userID: UUID,
        operationID: UUID,
        format: ReadingFormat,
        origin: ImportOrigin,
        result: ImportOutcome,
        documentID: UUID? = nil
    ) -> AnalyticsEvent {
        var fields: [String: AnalyticsValue] = [
            "operationId": .string(operationID.uuidString.lowercased()),
            "format": .string(format.rawValue),
            "origin": .string(origin.rawValue),
            "result": .string(result.rawValue),
        ]
        if let documentID, result == .completed {
            fields["documentId"] = reference(documentID, account: userID, domain: "document")
        }
        return AnalyticsEvent(
            name: .importFinished,
            userID: userID,
            fields: fields
        )
    }

    static func readingInterval(
        userID: UUID,
        sessionID: UUID,
        format: ReadingFormat,
        startedAt: Date,
        endedAt: Date,
        documentID: UUID? = nil
    ) -> AnalyticsEvent {
        var fields: [String: AnalyticsValue] = [
            "sessionId": .string(sessionID.uuidString.lowercased()),
            "format": .string(format.rawValue),
            "startedAt": .string(isoString(startedAt)),
            "endedAt": .string(isoString(endedAt)),
            "seconds": .integer(max(0, Int(endedAt.timeIntervalSince(startedAt).rounded()))),
        ]
        if let documentID {
            fields["documentId"] = reference(documentID, account: userID, domain: "document")
        }
        return AnalyticsEvent(
            name: .readingInterval,
            occurredAt: startedAt,
            userID: userID,
            fields: fields
        )
    }

    static func listeningInterval(
        userID: UUID,
        sessionID: UUID,
        format: ReadingFormat,
        voiceEngine: VoiceEngine,
        startedAt: Date,
        endedAt: Date,
        documentID: UUID? = nil
    ) -> AnalyticsEvent {
        var fields: [String: AnalyticsValue] = [
            "sessionId": .string(sessionID.uuidString.lowercased()),
            "format": .string(format.rawValue),
            "voiceEngine": .string(voiceEngine.rawValue),
            "startedAt": .string(isoString(startedAt)),
            "endedAt": .string(isoString(endedAt)),
            "seconds": .integer(max(0, Int(endedAt.timeIntervalSince(startedAt).rounded()))),
        ]
        if let documentID {
            fields["documentId"] = reference(documentID, account: userID, domain: "document")
        }
        return AnalyticsEvent(
            name: .listeningInterval,
            occurredAt: startedAt,
            userID: userID,
            fields: fields
        )
    }

    static func reviewStarted(userID: UUID, questionCount: Int, attemptID: UUID? = nil) -> AnalyticsEvent {
        var fields: [String: AnalyticsValue] = ["questionCount": .integer(questionCount)]
        if let attemptID {
            fields["attemptId"] = reference(attemptID, account: userID, domain: "review")
        }
        return AnalyticsEvent(name: .reviewStarted, userID: userID, fields: fields)
    }

    static func reviewCompleted(
        userID: UUID,
        questionCount: Int,
        duration: TimeInterval,
        attemptID: UUID? = nil
    ) -> AnalyticsEvent {
        var fields: [String: AnalyticsValue] = [
            "questionCount": .integer(questionCount),
            "durationSeconds": .integer(max(0, min(21_600, Int(duration.rounded())))),
        ]
        if let attemptID {
            fields["attemptId"] = reference(attemptID, account: userID, domain: "review")
        }
        return AnalyticsEvent(name: .reviewCompleted, userID: userID, fields: fields)
    }

    static func helpShown(userID: UUID, action: AnalyticsHelpAction) -> AnalyticsEvent {
        AnalyticsEvent(name: .helpShown, userID: userID, fields: ["action": .string(action.rawValue)])
    }
}

enum ImportOrigin: String, Sendable {
    case manual
    case bundledExample = "bundled_example"
}

enum ImportOutcome: String, Sendable {
    case completed
    case failed
    case cancelled
}

enum VoiceEngine: String, Sendable {
    case native
    case deepgram
}

/// One explicit consent change the reader made on this device and the server has
/// not confirmed yet. It is persisted before any network attempt so a queued
/// opt-out is never lost and a queued opt-in is never treated as granted early.
enum AnalyticsPendingConsent: String, Codable, Equatable, Sendable {
    case grant
    case revoke
}

/// The account-wide consent as this device knows it. `granted` is the state the
/// server confirmed last (or the cached legacy value before the first check);
/// `pending` is the reader's explicit, still unconfirmed change;
/// `serverUpdatedAt` is the opaque token of the server row this device observed,
/// used to detect a cross-device change before re-enabling consent.
struct AnalyticsConsentRecord: Codable, Equatable, Sendable {
    var granted: Bool = false
    var pending: AnalyticsPendingConsent?
    var serverUpdatedAt: String?
}

/// Persists consent per account, default off, separate from passage help,
/// cloud audio, and Repaso. The backend row is account-wide and authoritative;
/// this local record is a cache plus at most one pending explicit change.
final class AnalyticsConsentStore {
    static let policyVersion = "2026-12-09"

    private let defaults: UserDefaults
    private let keyPrefix = "analytics.consent.v2."
    private let legacyKeyPrefix = "analytics.consent."

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func record(for userID: UUID) -> AnalyticsConsentRecord {
        if let data = defaults.data(forKey: keyPrefix + userID.uuidString.lowercased()),
           let record = try? JSONDecoder().decode(AnalyticsConsentRecord.self, from: data) {
            return record
        }
        // A value written by the previous version is a cached state without a
        // pending change, so the next flush reconciles it against the account
        // row before sending anything.
        if defaults.bool(forKey: legacyKeyPrefix + userID.uuidString.lowercased()) {
            return AnalyticsConsentRecord(granted: true)
        }
        return AnalyticsConsentRecord()
    }

    func setRecord(_ record: AnalyticsConsentRecord, for userID: UUID) {
        guard let data = try? JSONEncoder().encode(record) else { return }
        defaults.set(data, forKey: keyPrefix + userID.uuidString.lowercased())
    }

    func isGranted(for userID: UUID) -> Bool {
        record(for: userID).granted
    }

    /// Seeds the confirmed state with no pending change. Used to seed tests and
    /// to reflect an explicit state that has no network round trip; the server
    /// row still wins on the next reconcile.
    func setGranted(_ granted: Bool, for userID: UUID) {
        var record = self.record(for: userID)
        record.granted = granted
        record.pending = nil
        setRecord(record, for: userID)
    }
}

/// Durable outbox. Events keep the account that created them; the file is
/// capped so a long offline period cannot grow without bound.
final class AnalyticsOutbox {
    static let maxEvents = 400
    static let maxAge: TimeInterval = 30 * 24 * 60 * 60

    private let fileURL: URL
    private let fileManager: FileManager

    init(fileURL: URL? = nil, fileManager: FileManager = .default) {
        self.fileManager = fileManager
        self.fileURL = fileURL ?? Self.defaultFileURL(fileManager: fileManager)
    }

    private static func defaultFileURL(fileManager: FileManager) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        return base
            .appendingPathComponent("Margen", isDirectory: true)
            .appendingPathComponent("analytics-outbox.json")
    }

    func load(now: Date = .now) -> [AnalyticsEvent] {
        guard let data = try? Data(contentsOf: fileURL),
              let events = try? Self.decoder.decode([AnalyticsEvent].self, from: data)
        else { return [] }
        return Self.trim(events, now: now)
    }

    func save(_ events: [AnalyticsEvent], now: Date = .now) {
        let trimmed = Self.trim(events, now: now)
        guard let data = try? Self.encoder.encode(trimmed) else { return }
        try? fileManager.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try? data.write(to: fileURL, options: .atomic)
    }

    static func trim(_ events: [AnalyticsEvent], now: Date = .now) -> [AnalyticsEvent] {
        let fresh = events
            .filter { now.timeIntervalSince($0.occurredAt) <= maxAge }
            .sorted { $0.occurredAt < $1.occurredAt }
        return Array(fresh.suffix(maxEvents))
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

enum AnalyticsClientError: Error, Equatable {
    case notConfigured
    case unauthorized
    case rejected
    case transient
    /// The account row changed on another device since this one last observed
    /// it, and the newer change was a revocation. Carries the server's current
    /// state so the caller can adopt it instead of retrying a stale grant.
    case conflict(AnalyticsRemoteConsent)
}

/// The account-wide consent state the backend reports. `updatedAt` is opaque:
/// the client compares it for equality only and never derives time from it.
struct AnalyticsRemoteConsent: Codable, Equatable, Sendable {
    let granted: Bool
    let policyVersion: String?
    let updatedAt: String?
}

/// Uploads consent and opt-in batches to the existing Node backend. The app
/// never talks to PostgreSQL or Supabase's database.
struct AnalyticsClient {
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
    private let apiToken: String?
    private let session: URLSession

    init(
        configuredURL: String? = Bundle.main.object(forInfoDictionaryKey: "MargenAPIBaseURL") as? String,
        token: String? = Bundle.main.object(forInfoDictionaryKey: "MargenAPIToken") as? String,
        session: URLSession = .shared
    ) {
        self.session = session
        let trimmedToken = token?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.apiToken = (trimmedToken?.isEmpty == false) ? trimmedToken : nil
        if let configuredURL, let url = URL(string: configuredURL),
           url.scheme == "https" || Self.allowsDevelopmentHTTP(host: url.host) {
            baseURL = url
        } else {
            baseURL = nil
        }
    }

    private static func allowsDevelopmentHTTP(host: String?) -> Bool {
        guard let host else { return false }
        #if DEBUG
        if host.hasSuffix(".ts.net") { return true }
        #endif
        return host == "localhost" || host == "127.0.0.1"
    }

    private struct ConsentPayload: Encodable {
        let granted: Bool
        let policyVersion: String
        let expectedUpdatedAt: String?
    }

    private struct BatchPayload: Encodable {
        let events: [AnalyticsEventPayload]
    }

    private struct ConsentEnvelope: Decodable {
        let analyticsConsent: AnalyticsRemoteConsent
    }

    /// Reads the account-wide consent from the authenticated backend. This is
    /// the only source that can turn sending back on.
    func fetchConsent(accessToken: String) async throws -> AnalyticsRemoteConsent {
        let data = try await request(
            method: "GET",
            path: "account/session",
            body: nil,
            accessToken: accessToken
        )
        guard let envelope = try? Self.decoder.decode(ConsentEnvelope.self, from: data) else {
            throw AnalyticsClientError.transient
        }
        return envelope.analyticsConsent
    }

    /// Writes one consent change. `expectedUpdatedAt` is the server row this
    /// device observed last; the backend uses it to refuse a stale opt-in over
    /// an unseen revocation, and answers 409 with its current state. An opt-out
    /// is always accepted.
    @discardableResult
    func updateConsent(
        granted: Bool,
        expectedUpdatedAt: String?,
        accessToken: String
    ) async throws -> AnalyticsRemoteConsent {
        let data = try await request(
            method: "POST",
            path: "analytics/consent",
            body: try Self.encoder.encode(ConsentPayload(
                granted: granted,
                policyVersion: AnalyticsConsentStore.policyVersion,
                expectedUpdatedAt: expectedUpdatedAt
            )),
            accessToken: accessToken
        )
        guard let envelope = try? Self.decoder.decode(ConsentEnvelope.self, from: data) else {
            throw AnalyticsClientError.transient
        }
        return envelope.analyticsConsent
    }

    func send(events: [AnalyticsEvent], accessToken: String) async throws {
        guard !events.isEmpty else { return }
        _ = try await request(
            method: "POST",
            path: "analytics/events",
            body: try Self.encoder.encode(BatchPayload(events: events.map(AnalyticsEventPayload.init))),
            accessToken: accessToken
        )
    }

    private func request(
        method: String,
        path: String,
        body: Data?,
        accessToken: String
    ) async throws -> Data {
        guard let baseURL else { throw AnalyticsClientError.notConfigured }
        let url = baseURL.appendingPathComponent("v1").appendingPathComponent(path)
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "X-Supabase-Auth")
        if let apiToken {
            request.setValue("Bearer \(apiToken)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request, delegate: NoRedirects())
        } catch {
            throw AnalyticsClientError.transient
        }
        guard let http = response as? HTTPURLResponse else { throw AnalyticsClientError.transient }
        switch http.statusCode {
        case 200..<300:
            return data
        case 409:
            if let envelope = try? Self.decoder.decode(ConsentEnvelope.self, from: data) {
                throw AnalyticsClientError.conflict(envelope.analyticsConsent)
            }
            throw AnalyticsClientError.rejected
        case 400, 413, 422:
            throw AnalyticsClientError.rejected
        case 401, 403:
            throw AnalyticsClientError.unauthorized
        default:
            throw AnalyticsClientError.transient
        }
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

/// Decides when a network path update means connectivity came back. The first
/// status `NWPathMonitor` reports is simply the path the app launched with, and
/// the session reconciliation already covers it. Scheduling a flush for that
/// first report would cancel the launch flush and add a second upload; only an
/// unsatisfied-to-satisfied transition is a recovery that needs a retry.
final class AnalyticsConnectivityGate: @unchecked Sendable {
    private let lock = NSLock()
    private var hasObserved = false
    private var wasSatisfied = false

    /// True only for a transition into `satisfied` after the first observation.
    func shouldScheduleFlush(for status: NWPath.Status) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let satisfied = status == .satisfied
        let recovered = hasObserved && satisfied && !wasSatisfied
        hasObserved = true
        wasSatisfied = satisfied
        return recovered
    }
}

/// Owns consent, the outbox, and the retry loop. The backend row is
/// account-wide and authoritative, so this device never reasserts cached local
/// consent: every flush reconciles the account state first, and only a
/// server-confirmed grant can upload. Turning consent off stops enqueueing and
/// discards that account's queued events immediately, even while the revocation
/// is still pending on the network. An explicit change made while a consent
/// request is in flight is never overwritten by that older answer: the answer is
/// discarded, the newer change is reconciled, and no batch can precede it.
@MainActor
final class AnalyticsService: ObservableObject {
    @Published private(set) var isEnabled = false
    @Published private(set) var pendingCount = 0
    /// True while an explicit change (grant or revocation) waits for the server
    /// to confirm it.
    @Published private(set) var isConsentPending = false
    /// The explicit change still waiting for server confirmation, if any. The
    /// account screen uses it to describe accurately what is pending.
    @Published private(set) var pendingConsent: AnalyticsPendingConsent?

    private let auth: SupabaseAuthController
    private let consent: AnalyticsConsentStore
    private let outbox: AnalyticsOutbox
    private let client: AnalyticsClient
    private let defaults: UserDefaults

    private var pending: [AnalyticsEvent]
    private var cancellables: Set<AnyCancellable> = []
    private var pathMonitor: NWPathMonitor?
    private var flushTask: Task<Void, Never>?
    /// The reconciliation begun by the latest session change. `start` applies the
    /// restored session through the same path, so a caller can wait for the
    /// settled account state instead of racing a timer.
    private var sessionReconciliation: Task<Void, Never>?
    private var reconciliationGeneration = 0
    private var isFlushing = false
    private var lastUserID: UUID?
    /// Monotonic per-account revision of explicit local consent changes. It is
    /// captured before a consent request and compared again when the answer
    /// arrives, so a response begun before a newer choice can never clear or
    /// replace that choice. In-memory is enough: a request never outlives the
    /// process that issued it, while the pending change itself is persisted.
    private var consentRevisions: [UUID: Int] = [:]

    init(
        auth: SupabaseAuthController,
        consent: AnalyticsConsentStore = AnalyticsConsentStore(),
        outbox: AnalyticsOutbox = AnalyticsOutbox(),
        client: AnalyticsClient = AnalyticsClient(),
        defaults: UserDefaults = .standard
    ) {
        self.auth = auth
        self.consent = consent
        self.outbox = outbox
        self.client = client
        self.defaults = defaults
        self.pending = outbox.load()
        self.pendingCount = pending.count
        self.lastUserID = auth.session?.userID
        refreshEnabledState()
    }

    /// Starts observing auth changes and network recovery. Safe to call once.
    func start() {
        // A restrictive per-request signal for provider attribution: while the
        // reader has consent off locally, provider requests say so and the
        // backend keeps their spend unassociated even if the server revocation
        // is still on its way. It only ever reports `false`; the app never
        // asserts a grant, so it cannot enable attribution.
        AccountSession.analyticsConsentProvider = { [weak self] () async -> Bool? in
            guard let self, let userID = self.auth.session?.userID else { return nil }
            return self.consent.record(for: userID).granted
        }

        // Apply the session this device already restored before subscribing, so
        // the launch reconciliation is observable. A session change published
        // later is delivered on the main queue because `@Published` announces it
        // before the property is readable.
        handleSessionChange(auth.session)
        auth.$session
            .removeDuplicates()
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] session in
                self?.handleSessionChange(session)
            }
            .store(in: &cancellables)

        let monitor = NWPathMonitor()
        let connectivity = AnalyticsConnectivityGate()
        monitor.pathUpdateHandler = { [weak self] path in
            guard connectivity.shouldScheduleFlush(for: path.status) else { return }
            Task { @MainActor [weak self] in
                self?.scheduleFlush()
            }
        }
        monitor.start(queue: DispatchQueue(label: "app.margen.analytics.network"))
        pathMonitor = monitor
    }

    var currentUserID: UUID? { auth.session?.userID }

    /// The reader's current choice for this account, including an explicit
    /// opt-in the server has not confirmed yet. Sending still requires the
    /// confirmation, so this may be on while `isEnabled` is false.
    func isGranted(for userID: UUID) -> Bool {
        let record = consent.record(for: userID)
        return record.granted || record.pending == .grant
    }

    /// Records an explicit reader change. An opt-out takes effect locally at
    /// once; an opt-in is persisted as pending and takes effect only when the
    /// server stores the grant. Both are retried until confirmed.
    func setConsent(_ granted: Bool) async {
        guard let userID = auth.session?.userID else { return }
        var record = consent.record(for: userID)
        if granted {
            // Already confirmed on this device: nothing to reassert.
            guard !(record.granted && record.pending == nil) else { return }
            record.granted = false
            record.pending = .grant
            advanceConsentRevision(for: userID)
            consent.setRecord(record, for: userID)
        } else {
            record.granted = false
            record.pending = .revoke
            advanceConsentRevision(for: userID)
            consent.setRecord(record, for: userID)
            discardPending(for: userID)
        }
        refreshEnabledState()
        await flush()
        if isConsentPending {
            // The change could not be confirmed now (offline, a transient
            // server error, or a flush already in flight). Keep it persisted and
            // retry once shortly; the network monitor and the next foreground
            // keep retrying until the server confirms it.
            scheduleFlush(after: 5)
        }
    }

    /// Records at most one app-active event per local day and account.
    func recordAppActive(at date: Date = .now) {
        guard let userID = enabledUser else { return }
        let day = AnalyticsEventFactory.localDay(date)
        let key = "analytics.appActiveDay.\(userID.uuidString.lowercased())"
        guard defaults.string(forKey: key) != day else { return }
        defaults.set(day, forKey: key)
        enqueue(AnalyticsEventFactory.appActive(userID: userID, at: date))
    }

    struct ActivityConsent: Equatable {
        fileprivate let userID: UUID
        fileprivate let version: String?
        fileprivate let revision: Int
    }

    /// Capture this before work that can finish under a different account
    /// or after the reader changes their statistics permission.
    var activityConsent: ActivityConsent? {
        guard let userID = enabledUser else { return nil }
        return ActivityConsent(
            userID: userID,
            version: consent.record(for: userID).serverUpdatedAt,
            revision: consentRevision(for: userID)
        )
    }

    func recordImportFinished(
        operationID: UUID,
        format: ReadingFormat,
        origin: ImportOrigin,
        result: ImportOutcome,
        documentID: UUID?,
        startedWith permission: ActivityConsent?
    ) {
        guard let permission, permission == activityConsent else { return }
        enqueue(AnalyticsEventFactory.importFinished(
            userID: permission.userID,
            operationID: operationID,
            format: format,
            origin: origin,
            result: result,
            documentID: documentID
        ))
    }

    func recordReadingInterval(
        sessionID: UUID,
        format: ReadingFormat,
        startedAt: Date,
        endedAt: Date,
        documentID: UUID,
        startedWith permission: ActivityConsent?
    ) {
        guard let permission, permission == activityConsent,
              endedAt.timeIntervalSince(startedAt) >= 1
        else { return }
        enqueue(AnalyticsEventFactory.readingInterval(
            userID: permission.userID,
            sessionID: sessionID,
            format: format,
            startedAt: startedAt,
            endedAt: endedAt,
            documentID: documentID
        ))
    }

    func recordListeningInterval(
        sessionID: UUID,
        format: ReadingFormat,
        voiceEngine: VoiceEngine,
        startedAt: Date,
        endedAt: Date,
        documentID: UUID,
        startedWith permission: ActivityConsent?
    ) {
        guard let permission, permission == activityConsent,
              endedAt.timeIntervalSince(startedAt) >= 1
        else { return }
        enqueue(AnalyticsEventFactory.listeningInterval(
            userID: permission.userID,
            sessionID: sessionID,
            format: format,
            voiceEngine: voiceEngine,
            startedAt: startedAt,
            endedAt: endedAt,
            documentID: documentID
        ))
    }

    func recordReviewStarted(attemptID: UUID, questionCount: Int, startedWith permission: ActivityConsent?) {
        guard let permission, permission == activityConsent else { return }
        enqueue(AnalyticsEventFactory.reviewStarted(
            userID: permission.userID,
            questionCount: questionCount,
            attemptID: attemptID
        ))
    }

    func recordReviewCompleted(attemptID: UUID, questionCount: Int, duration: TimeInterval) {
        guard let userID = enabledUser else { return }
        enqueue(AnalyticsEventFactory.reviewCompleted(
            userID: userID,
            questionCount: questionCount,
            duration: duration,
            attemptID: attemptID
        ))
    }

    func recordHelpShown(_ action: AnalyticsHelpAction, startedWith permission: ActivityConsent?) {
        guard let permission, permission == activityConsent else { return }
        enqueue(AnalyticsEventFactory.helpShown(userID: permission.userID, action: action))
    }

    /// Reconciles the account-wide consent with the backend and then sends one
    /// bounded batch. A flush never writes cached local consent: it only pushes
    /// an explicit pending change, and it uploads nothing without a
    /// server-confirmed grant. Failures keep the outbox and the explicit change
    /// intact for a later retry; event IDs are stable, so the server
    /// deduplicates a retried batch.
    func flush() async {
        guard !isFlushing,
              let userID = auth.session?.userID
        else { return }
        isFlushing = true
        defer { isFlushing = false }

        guard let accessToken = await auth.validAccessToken() else { return }

        // A consent request can be suspended while the reader changes their
        // choice. Every answer is applied only if the local consent revision
        // still matches the one captured before that request began; otherwise
        // it is stale, so the newer intent is reconciled instead. The loop is
        // bounded: repeated taps cannot keep a flush spinning.
        for _ in 0..<3 {
            guard auth.session?.userID == userID else { return }
            let revision = consentRevision(for: userID)
            switch await reconcileConsent(for: userID, accessToken: accessToken, revision: revision) {
            case .stale:
                continue
            case .unavailable:
                return
            case .confirmed:
                break
            }
            guard auth.session?.userID == userID else { return }

            // No batch leaves before the server state is known. Reconnecting
            // after another device revoked consent therefore stops a stale
            // upload, and a queued opt-out is delivered before any future event.
            guard confirmedGrant(for: userID) else {
                // The account row is off (or uses another policy version): its
                // queued events must never be uploaded.
                discardPending(for: userID)
                return
            }

            let ready = pending.filter { $0.userID == userID }
            guard !ready.isEmpty else { return }
            let batch = Array(ready.prefix(50))
            do {
                try await client.send(events: batch, accessToken: accessToken)
                let sent = Set(batch.map(\.id))
                pending.removeAll { sent.contains($0.id) }
                persist()
            } catch AnalyticsClientError.rejected {
                // The server will never accept these events (for example after a
                // schema version change); drop this batch instead of retrying it
                // forever. Nothing else is affected.
                let rejected = Set(batch.map(\.id))
                pending.removeAll { rejected.contains($0.id) }
                persist()
            } catch {
                return
            }
            return
        }
    }

    func scheduleFlush(after seconds: TimeInterval = 1.5) {
        flushTask?.cancel()
        flushTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
            guard !Task.isCancelled else { return }
            await self?.flush()
        }
    }

    // MARK: - Consent reconciliation

    /// Outcome of one account reconciliation attempt.
    private enum ConsentReconciliation {
        /// The record now reflects the latest local revision.
        case confirmed
        /// A newer explicit change arrived while the request was suspended, so
        /// the answer is stale and must not be applied. Reconcile again.
        case stale
        /// The server state could not be confirmed; nothing may be uploaded.
        case unavailable
    }

    /// Brings this device's record in line with the account row. Returns
    /// `.unavailable` when the server state could not be confirmed, which keeps
    /// everything local and prevents an upload. `revision` is the local consent
    /// revision captured before the request; an answer is only applied if the
    /// reader has not made a newer choice since.
    ///
    /// Cross-device policy: the server row wins over a cached state. An
    /// explicit change made on this device is delivered first; the backend
    /// refuses a grant whose expected row is stale and replies with the current
    /// one, so an opt-out from another device is adopted instead of being
    /// overwritten. Revocations are always accepted, so a reader's opt-out is
    /// never lost.
    private func reconcileConsent(
        for userID: UUID,
        accessToken: String,
        revision: Int
    ) async -> ConsentReconciliation {
        let record = consent.record(for: userID)
        if let change = record.pending {
            do {
                let remote = try await client.updateConsent(
                    granted: change == .grant,
                    expectedUpdatedAt: record.serverUpdatedAt,
                    accessToken: accessToken
                )
                return apply(remote, for: userID, revision: revision) ? .confirmed : .stale
            } catch AnalyticsClientError.conflict(let remote) {
                return apply(remote, for: userID, revision: revision) ? .confirmed : .stale
            } catch {
                return .unavailable
            }
        }

        do {
            let remote = try await client.fetchConsent(accessToken: accessToken)
            return apply(remote, for: userID, revision: revision) ? .confirmed : .stale
        } catch {
            // Without a fresh account state a cached grant cannot be trusted.
            return .unavailable
        }
    }

    /// Adopts a server state for one account only, and only if no newer local
    /// choice has been made since the request began. A policy version the app
    /// does not know counts as off, never as a grant.
    @discardableResult
    private func apply(
        _ remote: AnalyticsRemoteConsent,
        for userID: UUID,
        revision: Int
    ) -> Bool {
        // A response begun before a newer explicit change must never clear or
        // replace that pending change. It may still be the freshest row this
        // device has seen, so keep its opaque token for the retry.
        guard consentRevision(for: userID) == revision else {
            observeServerRow(remote, for: userID)
            return false
        }
        let wasEnabled = isEnabled && auth.session?.userID == userID
        var record = consent.record(for: userID)
        record.granted = remote.granted && remote.policyVersion == AnalyticsConsentStore.policyVersion
        record.pending = nil
        record.serverUpdatedAt = remote.updatedAt
        consent.setRecord(record, for: userID)
        if !record.granted {
            discardPending(for: userID)
        }
        refreshEnabledState()
        if record.granted, !wasEnabled, auth.session?.userID == userID {
            recordAppActive()
        }
        return true
    }

    /// Keeps only the opaque row token from a stale answer so the newer pending
    /// change is retried against the row this device just observed. The newer
    /// confirmed/pending values are left untouched.
    private func observeServerRow(_ remote: AnalyticsRemoteConsent, for userID: UUID) {
        var record = consent.record(for: userID)
        guard record.serverUpdatedAt != remote.updatedAt else { return }
        record.serverUpdatedAt = remote.updatedAt
        consent.setRecord(record, for: userID)
    }

    private func confirmedGrant(for userID: UUID) -> Bool {
        let record = consent.record(for: userID)
        return record.granted && record.pending == nil
    }

    // MARK: - Internals

    private func consentRevision(for userID: UUID) -> Int {
        consentRevisions[userID, default: 0]
    }

    private func advanceConsentRevision(for userID: UUID) {
        consentRevisions[userID] = consentRevision(for: userID) + 1
    }

    private var enabledUser: UUID? {
        guard let userID = auth.session?.userID, confirmedGrant(for: userID) else { return nil }
        return userID
    }

    private func handleSessionChange(_ session: SupabaseAuthSession?) {
        let newUser = session?.userID
        if let previous = lastUserID, previous != newUser {
            // Events belong to the account that created them. On a switch or
            // sign-out they are discarded, never reattached.
            discardPending(for: previous)
        }
        lastUserID = newUser
        refreshEnabledState()
        if newUser != nil {
            recordAppActive()
            startSessionReconciliation()
        }
    }

    /// Reconciles the account row (and uploads the one launch event) without
    /// waiting for the next scheduled retry. Any retry the launch event just
    /// scheduled is cancelled: this pass covers it.
    private func startSessionReconciliation() {
        flushTask?.cancel()
        flushTask = nil
        reconciliationGeneration += 1
        sessionReconciliation = Task { [weak self] in
            guard let self else { return }
            await self.flush()
        }
    }

    /// Completes when the flush begun by the latest session change has finished.
    /// A caller that needs the settled account state — the launch event already
    /// queued or uploaded, the observed consent row stored — can await this
    /// instead of sleeping and hoping the network finished. If a newer session
    /// change starts another reconciliation meanwhile, that one is awaited too.
    func awaitSessionReconciliation() async {
        for _ in 0..<8 {
            guard let task = sessionReconciliation else { return }
            let generation = reconciliationGeneration
            await task.value
            if reconciliationGeneration == generation { return }
        }
    }

    private func refreshEnabledState() {
        isEnabled = enabledUser != nil
        if let userID = auth.session?.userID {
            let pendingChange = consent.record(for: userID).pending
            isConsentPending = pendingChange != nil
            pendingConsent = pendingChange
        } else {
            isConsentPending = false
            pendingConsent = nil
        }
    }

    private func enqueue(_ event: AnalyticsEvent) {
        guard isEnabled, event.userID == enabledUser else { return }
        pending.append(event)
        pending = AnalyticsOutbox.trim(pending)
        persist()
        scheduleFlush()
    }

    private func discardPending(for userID: UUID) {
        pending.removeAll { $0.userID == userID }
        persist()
    }

    private func persist() {
        pendingCount = pending.count
        outbox.save(pending)
    }
}
