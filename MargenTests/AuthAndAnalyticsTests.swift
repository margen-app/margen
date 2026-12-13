import Network
import XCTest
@testable import Margen

/// Focused regressions for the opt-in analytics contract, the local outbox,
/// consent isolation, and the Supabase email/password client. They avoid the
/// network with a URLProtocol stub and an in-memory session store.
final class AuthAndAnalyticsTests: XCTestCase {
    private let userA = UUID(uuidString: "11111111-1111-4111-8111-111111111111")!
    private let userB = UUID(uuidString: "22222222-2222-4222-8222-222222222222")!
    private let projectURL = URL(string: "https://test.supabase.co")!

    override func tearDown() {
        AnalyticsStubURLProtocol.reset()
        super.tearDown()
    }

    // MARK: - Wire contract

    @MainActor
    func testEventPayloadUsesWhitelistedKeysAndNeverSendsTheAccount() throws {
        let event = AnalyticsEventFactory.readingInterval(
            userID: userA,
            sessionID: UUID(uuidString: "33333333-3333-4333-8333-333333333333")!,
            format: .epub,
            startedAt: Date(timeIntervalSince1970: 1_800_000_000),
            endedAt: Date(timeIntervalSince1970: 1_800_000_060)
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(AnalyticsEventPayload(event))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])

        XCTAssertEqual(Set(object.keys), ["id", "type", "occurredAt", "schemaVersion", "fields"])
        XCTAssertEqual(object["type"] as? String, "reading_interval")
        XCTAssertEqual(object["schemaVersion"] as? Int, 1)
        XCTAssertNil(object["userID"])
        XCTAssertNil(object["user_id"])

        let fields = try XCTUnwrap(object["fields"] as? [String: Any])
        XCTAssertEqual(
            Set(fields.keys),
            ["sessionId", "format", "startedAt", "endedAt", "seconds"]
        )
        XCTAssertEqual(fields["format"] as? String, "epub")
        XCTAssertEqual(fields["seconds"] as? Int, 60)
        XCTAssertNil(fields["title"])
        XCTAssertNil(fields["paragraph"])
    }

    @MainActor
    func testActivityReferencesLinkWithinOneAccountAndNeverSendLocalIdentifiers() throws {
        let localID = UUID()
        let startedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let endedAt = startedAt.addingTimeInterval(60)
        let imported = AnalyticsEventFactory.importFinished(
            userID: userA, operationID: UUID(), format: .epub,
            origin: .manual, result: .completed, documentID: localID
        )
        let read = AnalyticsEventFactory.readingInterval(
            userID: userA, sessionID: UUID(), format: .epub,
            startedAt: startedAt, endedAt: endedAt, documentID: localID
        )
        let listened = AnalyticsEventFactory.listeningInterval(
            userID: userA, sessionID: UUID(), format: .epub, voiceEngine: .native,
            startedAt: startedAt, endedAt: endedAt, documentID: localID
        )
        let otherAccount = AnalyticsEventFactory.readingInterval(
            userID: userB, sessionID: UUID(), format: .epub,
            startedAt: startedAt, endedAt: endedAt, documentID: localID
        )
        let failed = AnalyticsEventFactory.importFinished(
            userID: userA, operationID: UUID(), format: .epub,
            origin: .manual, result: .failed, documentID: localID
        )
        let review = AnalyticsEventFactory.reviewStarted(userID: userA, questionCount: 3, attemptID: localID)
        let completed = AnalyticsEventFactory.reviewCompleted(
            userID: userA, questionCount: 3, duration: 60, attemptID: localID
        )

        let document = try XCTUnwrap(imported.fields["documentId"])
        XCTAssertEqual(document, read.fields["documentId"])
        XCTAssertEqual(document, listened.fields["documentId"])
        XCTAssertNotNil(otherAccount.fields["documentId"])
        XCTAssertNotEqual(document, otherAccount.fields["documentId"])
        XCTAssertNil(failed.fields["documentId"])
        let attempt = try XCTUnwrap(review.fields["attemptId"])
        XCTAssertEqual(attempt, completed.fields["attemptId"])
        XCTAssertNotEqual(document, attempt)
        guard case let .string(reference) = document else { return XCTFail("Expected an opaque reference") }
        XCTAssertEqual(reference.count, 64)
        XCTAssertFalse(reference.localizedCaseInsensitiveContains(localID.uuidString))
    }

    @MainActor
    func testLegacyEventFieldsAndHelpStayInsideTheServerAllowlist() {
        let allowed: [AnalyticsEventName: Set<String>] = [
            .appActive: ["localDate", "timeZone"],
            .importFinished: ["operationId", "format", "origin", "result"],
            .readingInterval: ["sessionId", "format", "startedAt", "endedAt", "seconds"],
            .listeningInterval: ["sessionId", "format", "voiceEngine", "startedAt", "endedAt", "seconds"],
            .reviewStarted: ["questionCount"],
            .reviewCompleted: ["questionCount", "durationSeconds"],
            .helpShown: ["action"],
        ]
        let events = [
            AnalyticsEventFactory.appActive(userID: userA, at: Date()),
            AnalyticsEventFactory.importFinished(
                userID: userA,
                operationID: UUID(),
                format: .pdf,
                origin: .bundledExample,
                result: .cancelled
            ),
            AnalyticsEventFactory.readingInterval(
                userID: userA,
                sessionID: UUID(),
                format: .txt,
                startedAt: Date().addingTimeInterval(-30),
                endedAt: Date()
            ),
            AnalyticsEventFactory.listeningInterval(
                userID: userA,
                sessionID: UUID(),
                format: .txt,
                voiceEngine: .native,
                startedAt: Date().addingTimeInterval(-30),
                endedAt: Date()
            ),
            AnalyticsEventFactory.reviewStarted(userID: userA, questionCount: 3),
            AnalyticsEventFactory.reviewCompleted(
                userID: userA,
                questionCount: 3,
                duration: 120
            ),
            AnalyticsEventFactory.helpShown(userID: userA, action: .explica),
        ]
        for event in events {
            XCTAssertEqual(Set(event.fields.keys), allowed[event.name], "\(event.name)")
            for value in event.fields.values {
                switch value {
                case let .string(text):
                    XCTAssertFalse(text.contains(" "), "free-form values are not allowed: \(text)")
                case .integer:
                    break
                }
            }
        }
    }

    @MainActor
    func testAnalyticsClientPostsBatchWithTheIdentityHeaderOnly() async throws {
        let event = AnalyticsEventFactory.appActive(userID: userA, at: Date())
        AnalyticsStubURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/v1/analytics/events")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Supabase-Auth"), "Bearer access-token")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer shared-token")
            let body = try XCTUnwrap(request.bodyData)
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let events = try XCTUnwrap(object["events"] as? [[String: Any]])
            XCTAssertEqual(events.count, 1)
            XCTAssertNil(events[0]["userID"])
            return (Self.response(for: request, status: 200, body: Data("{}".utf8)))
        }
        let client = AnalyticsClient(
            configuredURL: "https://backend.example",
            token: "shared-token",
            session: AnalyticsStubURLProtocol.session()
        )
        try await client.send(events: [event], accessToken: "access-token")
        XCTAssertEqual(AnalyticsStubURLProtocol.requests.count, 1)
    }

    // MARK: - Consent and outbox

    @MainActor
    func testConsentIsOffByDefaultAndSeparatePerAccount() throws {
        let defaults = try isolatedDefaults()
        let store = AnalyticsConsentStore(defaults: defaults)
        XCTAssertFalse(store.isGranted(for: userA))
        XCTAssertFalse(store.isGranted(for: userB))

        store.setGranted(true, for: userA)
        XCTAssertTrue(store.isGranted(for: userA))
        XCTAssertFalse(store.isGranted(for: userB))
    }

    @MainActor
    func testOutboxPersistsTrimmedEvents() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("margen-outbox-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let outbox = AnalyticsOutbox(fileURL: url)

        let now = Date()
        let events = (0..<3).map { index in
            AnalyticsEventFactory.appActive(userID: userA, at: now.addingTimeInterval(TimeInterval(-index)))
        }
        outbox.save(events)
        let loaded = outbox.load()
        XCTAssertEqual(loaded.count, 3)
        XCTAssertEqual(Set(loaded.map(\.id)), Set(events.map(\.id)))

        let stale = AnalyticsEvent(
            name: .appActive,
            occurredAt: now.addingTimeInterval(-AnalyticsOutbox.maxAge - 60),
            userID: userA,
            fields: ["localDate": .string("2020-01-01"), "timeZone": .string("America/Lima")]
        )
        XCTAssertEqual(AnalyticsOutbox.trim([stale], now: now).count, 0)

        let many = (0..<(AnalyticsOutbox.maxEvents + 10)).map { index in
            AnalyticsEvent(
                name: .appActive,
                occurredAt: now.addingTimeInterval(TimeInterval(index)),
                userID: userA,
                fields: ["localDate": .string("2026-12-09"), "timeZone": .string("America/Lima")]
            )
        }
        XCTAssertEqual(AnalyticsOutbox.trim(many, now: now).count, AnalyticsOutbox.maxEvents)
    }

    @MainActor
    func testServiceStopsRecordingWithoutConsent() async throws {
        let (auth, consent, service, outboxURL) = try await makeService(consentGranted: false)
        defer { try? FileManager.default.removeItem(at: outboxURL) }
        XCTAssertTrue(auth.isSignedIn)
        service.recordAppActive()
        service.recordImportFinished(
            operationID: UUID(),
            format: .txt,
            origin: .manual,
            result: .completed,
            documentID: nil,
            startedWith: service.activityConsent
        )
        XCTAssertEqual(service.pendingCount, 0)
        XCTAssertFalse(service.isEnabled)
        XCTAssertTrue(consent.isGranted(for: userA) == false)
    }

    @MainActor
    func testServiceDropsThePreviousAccountQueueOnSignOut() async throws {
        let (auth, _, service, outboxURL) = try await makeService(
            consentGranted: true,
            analyticsClient: AnalyticsClient(configuredURL: nil, token: nil, session: AnalyticsStubURLProtocol.session())
        )
        defer { try? FileManager.default.removeItem(at: outboxURL) }
        service.recordAppActive()
        XCTAssertEqual(service.pendingCount, 1)

        await auth.signOut()
        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(service.pendingCount, 0)
        XCTAssertEqual(AnalyticsOutbox(fileURL: outboxURL).load().count, 0)
        XCTAssertFalse(service.isEnabled)
    }

    @MainActor
    func testFlushNeverSendsAnotherAccountsQueuedEvent() async throws {
        let operationID = UUID()
        AnalyticsStubURLProtocol.handler = { request in
            if request.httpMethod == "GET", request.url?.path == "/v1/account/session" {
                return (Self.response(
                    for: request,
                    status: 200,
                    body: Self.consentState(granted: true, updatedAt: "2026-12-09T10:00:00.000Z")
                ))
            }
            if request.url?.path == "/v1/analytics/consent" {
                return (Self.response(
                    for: request,
                    status: 200,
                    body: Self.consentState(granted: true, updatedAt: "2026-12-09T10:00:00.000Z")
                ))
            }
            let body = try XCTUnwrap(request.bodyData)
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let events = try XCTUnwrap(object["events"] as? [[String: Any]])
            // The launch flush also reaches this handler with its own single
            // app-active event; only the import batch carries import fields.
            XCTAssertEqual(events.count, 1)
            let event = try XCTUnwrap(events.first)
            if event["type"] as? String == "import_finished" {
                let fields = try XCTUnwrap(event["fields"] as? [String: Any])
                XCTAssertEqual(fields["result"] as? String, "completed")
                XCTAssertEqual(
                    fields["operationId"] as? String,
                    operationID.uuidString.lowercased(),
                    "the batch carries the event this account just recorded"
                )
            }
            return (Self.response(for: request, status: 200, body: Data("{}".utf8)))
        }

        let outboxURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("margen-outbox-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: outboxURL) }
        let outbox = AnalyticsOutbox(fileURL: outboxURL)
        outbox.save([
            AnalyticsEvent(
                name: .appActive,
                occurredAt: Date(),
                userID: userB,
                fields: ["localDate": .string("2026-12-09"), "timeZone": .string("America/Lima")]
            )
        ])

        let (auth, consent, service, _) = try await makeService(
            consentGranted: true,
            outbox: outbox,
            analyticsClient: AnalyticsClient(
                configuredURL: "https://backend.example",
                token: "shared-token",
                session: AnalyticsStubURLProtocol.session()
            )
        )
        _ = auth
        _ = consent

        // `makeService` already awaited the post-sign-in reconciliation, so
        // the launch event is settled before this account event is queued.
        service.recordImportFinished(
            operationID: operationID,
            format: .txt,
            origin: .manual,
            result: .completed,
            documentID: nil,
            startedWith: service.activityConsent
        )
        XCTAssertEqual(service.pendingCount, 2)

        await service.flush()
        XCTAssertEqual(service.pendingCount, 1, "the other account's event stays queued")
        let remaining = outbox.load()
        XCTAssertEqual(remaining.count, 1)
        XCTAssertEqual(remaining.first?.userID, userB)
    }

    // MARK: - Launch and connectivity lifecycle

    /// The first path update is the state the app launched with, already
    /// covered by the session reconciliation. Only regaining connectivity
    /// schedules a retry; otherwise the launch flush would be cancelled and
    /// repeated.
    @MainActor
    func testConnectivitySchedulesRetryOnlyWhenAPathRecovers() {
        let gate = AnalyticsConnectivityGate()
        XCTAssertFalse(
            gate.shouldScheduleFlush(for: .satisfied),
            "the launch path must not replace the launch reconcile"
        )
        XCTAssertFalse(gate.shouldScheduleFlush(for: .satisfied))
        XCTAssertFalse(gate.shouldScheduleFlush(for: .unsatisfied))
        XCTAssertFalse(gate.shouldScheduleFlush(for: .unsatisfied))
        XCTAssertTrue(
            gate.shouldScheduleFlush(for: .satisfied),
            "regaining connectivity retries what was queued offline"
        )
        XCTAssertFalse(gate.shouldScheduleFlush(for: .satisfied))
    }

    // MARK: - Cross-device consent reconciliation

    @MainActor
    func testNormalFlushReconcilesConsentAndNeverRewritesIt() async throws {
        AnalyticsStubURLProtocol.handler = { request in
            if request.httpMethod == "GET", request.url?.path == "/v1/account/session" {
                return (Self.response(
                    for: request,
                    status: 200,
                    body: Self.consentState(granted: true, updatedAt: "2026-12-09T10:00:00.000Z")
                ))
            }
            return (Self.response(for: request, status: 200, body: Data("{}".utf8)))
        }
        let (_, _, service, outboxURL) = try await makeService(
            consentGranted: true,
            analyticsClient: AnalyticsClient(
                configuredURL: "https://backend.example",
                token: "shared-token",
                session: AnalyticsStubURLProtocol.session()
            )
        )
        defer { try? FileManager.default.removeItem(at: outboxURL) }
        // `makeService` already awaited the reconcile and its one app-active
        // event, so the request log starts from a settled account.
        AnalyticsStubURLProtocol.clearRequests()

        service.recordImportFinished(
            operationID: UUID(),
            format: .txt,
            origin: .manual,
            result: .completed,
            documentID: nil,
            startedWith: service.activityConsent
        )
        await service.flush()

        let calls = AnalyticsStubURLProtocol.calls
        XCTAssertEqual(calls.filter { $0 == "POST /v1/analytics/consent" }.count, 0)
        XCTAssertEqual(calls.filter { $0 == "POST /v1/analytics/events" }.count, 1)
        XCTAssertTrue(calls.contains("GET /v1/account/session"))
        XCTAssertEqual(service.pendingCount, 0)
    }

    @MainActor
    func testStaleCachedGrantAdoptsServerRevocationAndPurgesTheQueue() async throws {
        let outboxURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("margen-outbox-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: outboxURL) }
        let outbox = AnalyticsOutbox(fileURL: outboxURL)
        outbox.save([
            AnalyticsEventFactory.appActive(userID: userA, at: Date())
        ])

        AnalyticsStubURLProtocol.handler = { request in
            if request.httpMethod == "GET", request.url?.path == "/v1/account/session" {
                return (Self.response(
                    for: request,
                    status: 200,
                    body: Self.consentState(granted: false, updatedAt: "2026-12-09T11:00:00.000Z")
                ))
            }
            return (Self.response(for: request, status: 200, body: Data("{}".utf8)))
        }

        let (_, consent, service, _) = try await makeService(
            consentGranted: true,
            outbox: outbox,
            analyticsClient: AnalyticsClient(
                configuredURL: "https://backend.example",
                token: "shared-token",
                session: AnalyticsStubURLProtocol.session()
            )
        )
        // The launch reconciliation already observed the revoked row.
        AnalyticsStubURLProtocol.clearRequests()

        await service.flush()

        XCTAssertFalse(service.isEnabled, "a cached grant cannot survive the server revocation")
        XCTAssertFalse(service.isGranted(for: userA))
        XCTAssertFalse(consent.isGranted(for: userA))
        XCTAssertEqual(consent.record(for: userA).serverUpdatedAt, "2026-12-09T11:00:00.000Z")
        XCTAssertEqual(service.pendingCount, 0, "the account's queued events are discarded")
        XCTAssertEqual(outbox.load().count, 0)
        XCTAssertFalse(AnalyticsStubURLProtocol.calls.contains("POST /v1/analytics/events"))
    }

    @MainActor
    func testOptOutDeletesTheQueueImmediatelyAndRetriesTheRevocation() async throws {
        final class Attempts {
            var consentCalls = 0
            var accepted = false
        }
        let attempts = Attempts()
        AnalyticsStubURLProtocol.handler = { request in
            if request.httpMethod == "GET", request.url?.path == "/v1/account/session" {
                return (Self.response(
                    for: request,
                    status: 200,
                    body: Self.consentState(granted: true, updatedAt: "2026-12-09T10:00:00.000Z")
                ))
            }
            if request.url?.path == "/v1/analytics/consent" {
                attempts.consentCalls += 1
                let body = try XCTUnwrap(request.bodyData)
                let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
                XCTAssertEqual(object["granted"] as? Bool, false)
                if !attempts.accepted {
                    return (Self.response(for: request, status: 503, body: Data("{}".utf8)))
                }
                return (Self.response(
                    for: request,
                    status: 200,
                    body: Self.consentState(granted: false, updatedAt: "2026-12-09T12:00:00.000Z")
                ))
            }
            return (Self.response(for: request, status: 200, body: Data("{}".utf8)))
        }

        let outboxURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("margen-outbox-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: outboxURL) }
        let (_, consent, service, _) = try await makeService(
            consentGranted: true,
            analyticsClient: AnalyticsClient(
                configuredURL: "https://backend.example",
                token: "shared-token",
                session: AnalyticsStubURLProtocol.session()
            )
        )
        // The launch reconciliation already finished; the queue starts empty.
        service.recordImportFinished(
            operationID: UUID(),
            format: .txt,
            origin: .manual,
            result: .completed,
            documentID: nil,
            startedWith: service.activityConsent
        )
        XCTAssertEqual(service.pendingCount, 1)

        // The server is temporarily unreachable: the local opt-out still wins.
        await service.setConsent(false)
        XCTAssertFalse(service.isEnabled)
        XCTAssertFalse(service.isGranted(for: userA))
        XCTAssertFalse(consent.isGranted(for: userA))
        XCTAssertEqual(service.pendingCount, 0)
        XCTAssertTrue(service.isConsentPending, "the revocation is persisted for retry")
        XCTAssertTrue(attempts.consentCalls >= 1)

        // On reconnect the revocation is delivered without any event batch.
        attempts.accepted = true
        AnalyticsStubURLProtocol.clearRequests()
        await service.flush()
        XCTAssertFalse(service.isConsentPending)
        XCTAssertFalse(consent.isGranted(for: userA))
        XCTAssertTrue(AnalyticsStubURLProtocol.calls.contains("POST /v1/analytics/consent"))
        XCTAssertFalse(AnalyticsStubURLProtocol.calls.contains("POST /v1/analytics/events"))
    }

    @MainActor
    func testOptInStaysPendingAndUploadsNothingUntilTheServerConfirms() async throws {
        final class Attempts {
            var accepted = false
        }
        let attempts = Attempts()
        AnalyticsStubURLProtocol.handler = { request in
            if request.httpMethod == "GET", request.url?.path == "/v1/account/session" {
                return (Self.response(
                    for: request,
                    status: 200,
                    body: Self.consentState(granted: false, updatedAt: "2026-12-09T10:00:00.000Z")
                ))
            }
            if request.url?.path == "/v1/analytics/consent" {
                if !attempts.accepted {
                    return (Self.response(for: request, status: 503, body: Data("{}".utf8)))
                }
                return (Self.response(
                    for: request,
                    status: 200,
                    body: Self.consentState(granted: true, updatedAt: "2026-12-09T13:00:00.000Z")
                ))
            }
            return (Self.response(for: request, status: 200, body: Data("{}".utf8)))
        }

        let (_, consent, service, outboxURL) = try await makeService(
            consentGranted: false,
            analyticsClient: AnalyticsClient(
                configuredURL: "https://backend.example",
                token: "shared-token",
                session: AnalyticsStubURLProtocol.session()
            )
        )
        defer { try? FileManager.default.removeItem(at: outboxURL) }
        // `makeService` already observed the revoked row this device will use as
        // `expectedUpdatedAt`.
        AnalyticsStubURLProtocol.clearRequests()

        await service.setConsent(true)

        // The reader's choice is kept, but nothing is enabled or uploaded yet.
        XCTAssertTrue(service.isGranted(for: userA))
        XCTAssertFalse(service.isEnabled)
        XCTAssertTrue(service.isConsentPending)
        XCTAssertEqual(consent.record(for: userA).pending, AnalyticsPendingConsent.grant)
        XCTAssertEqual(service.pendingCount, 0)
        XCTAssertFalse(AnalyticsStubURLProtocol.calls.contains("POST /v1/analytics/events"))
        service.recordImportFinished(
            operationID: UUID(),
            format: .txt,
            origin: .manual,
            result: .completed,
            documentID: nil,
            startedWith: service.activityConsent
        )
        XCTAssertEqual(service.pendingCount, 0, "nothing is collected before the grant is stored")

        // Once the server stores the grant, sending is enabled.
        attempts.accepted = true
        await service.flush()
        XCTAssertTrue(service.isEnabled)
        XCTAssertFalse(service.isConsentPending)
        XCTAssertNil(consent.record(for: userA).pending)
        XCTAssertEqual(consent.record(for: userA).serverUpdatedAt, "2026-12-09T13:00:00.000Z")

        // Retry order: the consent write always precedes the first batch.
        let calls = AnalyticsStubURLProtocol.calls
        let consentIndex = try XCTUnwrap(calls.firstIndex(of: "POST /v1/analytics/consent"))
        if let eventIndex = calls.firstIndex(of: "POST /v1/analytics/events") {
            XCTAssertLessThan(consentIndex, eventIndex)
        }
    }

    @MainActor
    func testStaleGrantConflictAdoptsTheServerRevocation() async throws {
        final class Attempts {
            var conflict = false
        }
        let attempts = Attempts()
        AnalyticsStubURLProtocol.handler = { request in
            if request.httpMethod == "GET", request.url?.path == "/v1/account/session" {
                return (Self.response(
                    for: request,
                    status: 200,
                    body: Self.consentState(granted: false, updatedAt: "2026-12-09T09:00:00.000Z")
                ))
            }
            if request.url?.path == "/v1/analytics/consent" {
                if attempts.conflict {
                    let body = try XCTUnwrap(request.bodyData)
                    let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
                    XCTAssertEqual(object["granted"] as? Bool, true)
                    XCTAssertEqual(object["expectedUpdatedAt"] as? String, "2026-12-09T09:00:00.000Z")
                    return (Self.response(
                        for: request,
                        status: 409,
                        body: Self.conflictState(granted: false, updatedAt: "2026-12-09T10:30:00.000Z")
                    ))
                }
                return (Self.response(for: request, status: 503, body: Data("{}".utf8)))
            }
            return (Self.response(for: request, status: 200, body: Data("{}".utf8)))
        }

        let (_, consent, service, outboxURL) = try await makeService(
            consentGranted: false,
            analyticsClient: AnalyticsClient(
                configuredURL: "https://backend.example",
                token: "shared-token",
                session: AnalyticsStubURLProtocol.session()
            )
        )
        defer { try? FileManager.default.removeItem(at: outboxURL) }
        // The launch reconciliation already observed the row revoked at 09:00;
        // the reader now opts in offline.
        await service.setConsent(true)
        XCTAssertEqual(consent.record(for: userA).pending, AnalyticsPendingConsent.grant)

        // Meanwhile another device revoked it again at 10:30.
        attempts.conflict = true
        AnalyticsStubURLProtocol.clearRequests()
        await service.flush()

        XCTAssertFalse(service.isEnabled)
        XCTAssertFalse(service.isGranted(for: userA))
        XCTAssertNil(consent.record(for: userA).pending)
        XCTAssertEqual(consent.record(for: userA).serverUpdatedAt, "2026-12-09T10:30:00.000Z")
        XCTAssertFalse(AnalyticsStubURLProtocol.calls.contains("POST /v1/analytics/events"))
    }

    @MainActor
    func testLocalOptOutSendsOnlyARestrictiveAttributionSignal() async throws {
        AnalyticsStubURLProtocol.handler = { request in
            if request.httpMethod == "GET", request.url?.path == "/v1/account/session" {
                return (Self.response(
                    for: request,
                    status: 200,
                    body: Self.consentState(granted: true, updatedAt: "2026-12-09T10:00:00.000Z")
                ))
            }
            if request.url?.path == "/v1/analytics/consent" {
                return (Self.response(
                    for: request,
                    status: 200,
                    body: Self.consentState(granted: false, updatedAt: "2026-12-09T12:00:00.000Z")
                ))
            }
            if request.url?.path == "/v1/pista" {
                return (Self.response(
                    for: request,
                    status: 200,
                    body: Data(#"{"hint":"Mira la idea principal."}"#.utf8)
                ))
            }
            return (Self.response(for: request, status: 200, body: Data("{}".utf8)))
        }

        let (_, _, service, outboxURL) = try await makeService(
            consentGranted: true,
            analyticsClient: AnalyticsClient(
                configuredURL: "https://backend.example",
                token: "shared-token",
                session: AnalyticsStubURLProtocol.session()
            )
        )
        defer { try? FileManager.default.removeItem(at: outboxURL) }
        // `makeService` already settled the launch grant, so the attribution
        // checks below start from a confirmed grant.
        let api = ReaderAPI(
            configuredURL: "https://backend.example",
            token: "shared-token",
            session: AnalyticsStubURLProtocol.session(),
            identityToken: { () async -> String? in "access-token" }
        )

        AnalyticsStubURLProtocol.clearRequests()
        _ = try? await api.hint("Texto con cuatro unidades.")
        let grantedRequest = try XCTUnwrap(AnalyticsStubURLProtocol.requests.first)
        XCTAssertNil(
            grantedRequest.value(forHTTPHeaderField: "X-Margen-Analytics-Consent"),
            "a client grant is never asserted to the server"
        )

        await service.setConsent(false)
        AnalyticsStubURLProtocol.clearRequests()
        _ = try? await api.hint("Texto con cuatro unidades.")
        let deniedRequest = try XCTUnwrap(AnalyticsStubURLProtocol.requests.first)
        XCTAssertEqual(
            deniedRequest.value(forHTTPHeaderField: "X-Margen-Analytics-Consent"),
            "denied"
        )
    }

    // MARK: - Consent read races a newer local choice

    /// A consent read that is suspended while the reader opts out must never
    /// apply its stale grant: the pending revocation stays, the queue stays
    /// empty, and no event batch is issued before the revocation is confirmed.
    @MainActor
    func testStaleConsentReadCannotEraseAnOptOutEnteredDuringTheAwait() async throws {
        let gate = ConsentRequestGate()
        let releaseFetch = DispatchSemaphore(value: 0)
        AnalyticsStubURLProtocol.handler = { request in
            if request.httpMethod == "GET", request.url?.path == "/v1/account/session" {
                if gate.shouldHoldFetch() {
                    _ = releaseFetch.wait(timeout: .now() + 5)
                }
                // The row as it was when the request began: still granted.
                return (Self.response(
                    for: request,
                    status: 200,
                    body: Self.consentState(granted: true, updatedAt: "2026-12-09T10:00:00.000Z")
                ))
            }
            if request.url?.path == "/v1/analytics/consent" {
                if !gate.isConsentAccepted() {
                    return (Self.response(for: request, status: 503, body: Data("{}".utf8)))
                }
                let body = try XCTUnwrap(request.bodyData)
                let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
                XCTAssertEqual(object["granted"] as? Bool, false)
                return (Self.response(
                    for: request,
                    status: 200,
                    body: Self.consentState(granted: false, updatedAt: "2026-12-09T12:00:00.000Z")
                ))
            }
            return (Self.response(for: request, status: 200, body: Data("{}".utf8)))
        }

        let (_, consent, service, outboxURL) = try await makeService(
            consentGranted: true,
            analyticsClient: AnalyticsClient(
                configuredURL: "https://backend.example",
                token: "shared-token",
                session: AnalyticsStubURLProtocol.session()
            )
        )
        defer { try? FileManager.default.removeItem(at: outboxURL) }
        // `makeService` already finished the post-sign-in reconcile; queue one
        // event for the signed-in account.
        AnalyticsStubURLProtocol.clearRequests()
        service.recordImportFinished(
            operationID: UUID(),
            format: .txt,
            origin: .manual,
            result: .completed,
            documentID: nil,
            startedWith: service.activityConsent
        )
        XCTAssertEqual(service.pendingCount, 1)
        // Keep the enqueue-triggered retry out of the way; the controlled flush
        // below is the one whose consent read is suspended.
        service.scheduleFlush(after: 60)

        gate.holdNextFetch()
        let flushing = Task { await service.flush() }
        try await waitUntil("the consent read to start") { gate.hasFetchStarted() }

        // The reader turns consent off while the read is still suspended.
        await service.setConsent(false)
        XCTAssertFalse(service.isEnabled)
        XCTAssertFalse(service.isGranted(for: userA))
        XCTAssertFalse(consent.isGranted(for: userA))
        XCTAssertEqual(consent.record(for: userA).pending, .revoke)
        XCTAssertTrue(service.isConsentPending)
        XCTAssertEqual(service.pendingCount, 0, "the queue is cleared immediately")
        XCTAssertFalse(AnalyticsStubURLProtocol.calls.contains("POST /v1/analytics/events"))

        // The stale grant answer arrives now.
        releaseFetch.signal()
        await flushing.value
        // The stale answer was rejected and the newer opt-out was retried as a
        // consent write; no batch may have been issued instead.
        try await waitUntil("the newer opt-out to be retried") {
            AnalyticsStubURLProtocol.calls.contains("POST /v1/analytics/consent")
        }

        XCTAssertEqual(
            consent.record(for: userA).pending,
            .revoke,
            "the stale read must not clear the newer opt-out"
        )
        XCTAssertFalse(consent.record(for: userA).granted)
        XCTAssertFalse(service.isEnabled)
        XCTAssertFalse(service.isGranted(for: userA))
        XCTAssertTrue(service.isConsentPending)
        XCTAssertEqual(service.pendingCount, 0)
        XCTAssertEqual(AnalyticsOutbox(fileURL: outboxURL).load().count, 0)
        XCTAssertFalse(
            AnalyticsStubURLProtocol.calls.contains("POST /v1/analytics/events"),
            "no batch may be issued before the revocation is confirmed"
        )

        // Once the server accepts the revocation, it settles and still no batch
        // is uploaded for the revoked account.
        gate.acceptConsent()
        AnalyticsStubURLProtocol.clearRequests()
        await service.flush()
        XCTAssertNil(consent.record(for: userA).pending)
        XCTAssertFalse(consent.record(for: userA).granted)
        XCTAssertFalse(service.isConsentPending)
        XCTAssertFalse(service.isEnabled)
        XCTAssertTrue(AnalyticsStubURLProtocol.calls.contains("POST /v1/analytics/consent"))
        XCTAssertFalse(AnalyticsStubURLProtocol.calls.contains("POST /v1/analytics/events"))
    }

    /// The inverse: a stale revoked read must not erase an opt-in entered while
    /// the read was suspended, and nothing is collected or uploaded until the
    /// server stores the grant.
    @MainActor
    func testStaleConsentReadCannotEraseAnOptInEnteredDuringTheAwait() async throws {
        let gate = ConsentRequestGate()
        let releaseFetch = DispatchSemaphore(value: 0)
        AnalyticsStubURLProtocol.handler = { request in
            if request.httpMethod == "GET", request.url?.path == "/v1/account/session" {
                if gate.shouldHoldFetch() {
                    _ = releaseFetch.wait(timeout: .now() + 5)
                    // While it was suspended another device wrote the row: it
                    // is still revoked, but its token is newer.
                    return (Self.response(
                        for: request,
                        status: 200,
                        body: Self.consentState(granted: false, updatedAt: "2026-12-09T10:00:00.000Z")
                    ))
                }
                if gate.isConsentAccepted() {
                    return (Self.response(
                        for: request,
                        status: 200,
                        body: Self.consentState(granted: true, updatedAt: "2026-12-09T13:00:00.000Z")
                    ))
                }
                return (Self.response(
                    for: request,
                    status: 200,
                    body: Self.consentState(granted: false, updatedAt: "2026-12-09T09:00:00.000Z")
                ))
            }
            if request.url?.path == "/v1/analytics/consent" {
                let body = try XCTUnwrap(request.bodyData)
                let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
                XCTAssertEqual(object["granted"] as? Bool, true)
                XCTAssertEqual(
                    object["expectedUpdatedAt"] as? String,
                    "2026-12-09T10:00:00.000Z",
                    "the newer grant retries against the row observed during the await"
                )
                if !gate.isConsentAccepted() {
                    return (Self.response(for: request, status: 503, body: Data("{}".utf8)))
                }
                return (Self.response(
                    for: request,
                    status: 200,
                    body: Self.consentState(granted: true, updatedAt: "2026-12-09T13:00:00.000Z")
                ))
            }
            return (Self.response(for: request, status: 200, body: Data("{}".utf8)))
        }

        let (_, consent, service, outboxURL) = try await makeService(
            consentGranted: false,
            analyticsClient: AnalyticsClient(
                configuredURL: "https://backend.example",
                token: "shared-token",
                session: AnalyticsStubURLProtocol.session()
            )
        )
        defer { try? FileManager.default.removeItem(at: outboxURL) }
        // The launch reconciliation already observed the revoked row at 09:00.
        AnalyticsStubURLProtocol.clearRequests()
        service.scheduleFlush(after: 60)

        gate.holdNextFetch()
        let flushing = Task { await service.flush() }
        try await waitUntil("the consent read to start") { gate.hasFetchStarted() }

        // The reader opts in while the revoked read is still suspended.
        await service.setConsent(true)
        XCTAssertTrue(service.isGranted(for: userA))
        XCTAssertEqual(consent.record(for: userA).pending, .grant)
        XCTAssertEqual(consent.record(for: userA).serverUpdatedAt, "2026-12-09T09:00:00.000Z")
        XCTAssertTrue(service.isConsentPending)
        XCTAssertFalse(service.isEnabled)
        XCTAssertEqual(service.pendingCount, 0)

        releaseFetch.signal()
        await flushing.value
        try await waitUntil("the newer opt-in to be retried") {
            AnalyticsStubURLProtocol.calls.contains("POST /v1/analytics/consent")
        }

        XCTAssertEqual(
            consent.record(for: userA).pending,
            .grant,
            "the stale revoked read must not clear the newer opt-in"
        )
        XCTAssertFalse(consent.record(for: userA).granted)
        XCTAssertEqual(
            consent.record(for: userA).serverUpdatedAt,
            "2026-12-09T10:00:00.000Z",
            "only the observed row token is kept from a stale answer"
        )
        XCTAssertTrue(service.isGranted(for: userA), "the reader's choice is preserved")
        XCTAssertFalse(service.isEnabled, "nothing is active until the server confirms")
        XCTAssertFalse(
            AnalyticsStubURLProtocol.calls.contains("POST /v1/analytics/events"),
            "no batch may be issued before the grant is confirmed"
        )

        // The server stores the grant: activation now takes effect, and any
        // later batch is ordered after the consent write.
        gate.acceptConsent()
        AnalyticsStubURLProtocol.clearRequests()
        await service.flush()
        XCTAssertTrue(service.isEnabled)
        XCTAssertFalse(service.isConsentPending)
        XCTAssertNil(consent.record(for: userA).pending)
        XCTAssertEqual(consent.record(for: userA).serverUpdatedAt, "2026-12-09T13:00:00.000Z")

        await service.flush()
        let calls = AnalyticsStubURLProtocol.calls
        let consentIndex = try XCTUnwrap(calls.firstIndex(of: "POST /v1/analytics/consent"))
        if let eventIndex = calls.firstIndex(of: "POST /v1/analytics/events") {
            XCTAssertLessThan(consentIndex, eventIndex, "consent is written before any batch")
        }
    }

    // MARK: - Consent copy

    func testConsentStatusCopyNeverClaimsActivationWhilePending() {
        let pendingGrant = AnalyticsConsentStatusCopy.text(pending: .grant, isEnabled: false)
        XCTAssertTrue(pendingGrant.lowercased().contains("pendiente"))
        XCTAssertFalse(pendingGrant.lowercased().contains("activadas"))
        XCTAssertTrue(pendingGrant.lowercased().contains("no se envía nada"))
        XCTAssertTrue(pendingGrant.lowercased().contains("servidor"))

        let pendingRevoke = AnalyticsConsentStatusCopy.text(pending: .revoke, isEnabled: false)
        XCTAssertTrue(pendingRevoke.lowercased().contains("desactivad"))
        XCTAssertTrue(pendingRevoke.lowercased().contains("sincronizar"))
        XCTAssertTrue(pendingRevoke.lowercased().contains("se dejó de recopilar"))

        XCTAssertEqual(
            AnalyticsConsentStatusCopy.text(pending: nil, isEnabled: true),
            "Estadísticas activas: solo se envía actividad cuando el servidor confirma el permiso."
        )
        XCTAssertEqual(
            AnalyticsConsentStatusCopy.text(pending: nil, isEnabled: false),
            "Estadísticas desactivadas."
        )
    }

    @MainActor
    func testReadingIntervalKeepsIndependentOfListeningIntervals() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let reading = AnalyticsEventFactory.readingInterval(
            userID: userA,
            sessionID: UUID(),
            format: .txt,
            startedAt: start,
            endedAt: start.addingTimeInterval(90)
        )
        let listening = AnalyticsEventFactory.listeningInterval(
            userID: userA,
            sessionID: UUID(),
            format: .txt,
            voiceEngine: .deepgram,
            startedAt: start.addingTimeInterval(30),
            endedAt: start.addingTimeInterval(60)
        )
        XCTAssertEqual(reading.fields["seconds"], .integer(90))
        XCTAssertEqual(listening.fields["seconds"], .integer(30))
        // They are separate event types: the app never derives a combined
        // reading+listening total, so the overlap cannot be double counted.
        XCTAssertNotEqual(reading.name, listening.name)
    }

    // MARK: - Supabase Auth

    @MainActor
    func testSignInStoresTheSessionAndSendsThePasswordGrant() async throws {
        let storage = MemorySessionStorage()
        AnalyticsStubURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/auth/v1/token")
            XCTAssertEqual(request.url?.query, "grant_type=password")
            XCTAssertEqual(request.value(forHTTPHeaderField: "apikey"), "anon-key")
            // A publishable key is not a JWT; sending it as Bearer makes the
            // gateway reject the request, so the key stays in `apikey` only.
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            let body = try XCTUnwrap(request.bodyData)
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            XCTAssertEqual(object["email"] as? String, "reader@example.com")
            XCTAssertEqual(object["password"] as? String, "secret1")
            return (Self.response(for: request, status: 200, body: Self.sessionJSON()))
        }
        let auth = SupabaseAuthController(
            configuration: SupabaseAuthConfiguration(projectURL: projectURL, apiKey: "anon-key"),
            storage: storage,
            urlSession: AnalyticsStubURLProtocol.session()
        )
        try await auth.signIn(email: "Reader@Example.com", password: "secret1")

        XCTAssertEqual(auth.session?.user.email, "reader@example.com")
        XCTAssertEqual(auth.session?.user.username, "lectora")
        XCTAssertEqual(storage.session?.accessToken, "access-token")
    }

    @MainActor
    func testSignUpSendsOptionalUsernameAndHandlesConfirmationRequired() async throws {
        let storage = MemorySessionStorage()
        AnalyticsStubURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/auth/v1/signup")
            let body = try XCTUnwrap(request.bodyData)
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            let data = try XCTUnwrap(object["data"] as? [String: Any])
            XCTAssertEqual(data["username"] as? String, "lectora")
            let json = try JSONSerialization.data(withJSONObject: [
                "user": [
                    "id": self.userA.uuidString.lowercased(),
                    "email": "reader@example.com",
                ],
            ])
            return (Self.response(for: request, status: 200, body: json))
        }
        let auth = SupabaseAuthController(
            configuration: SupabaseAuthConfiguration(projectURL: projectURL, apiKey: "anon-key"),
            storage: storage,
            urlSession: AnalyticsStubURLProtocol.session()
        )
        let outcome = try await auth.signUp(
            email: "reader@example.com",
            password: "secret1",
            username: "lectora"
        )
        XCTAssertEqual(outcome, .confirmationRequired)
        XCTAssertNil(auth.session)
        XCTAssertNil(storage.session)
    }

    @MainActor
    func testExpiredSessionRefreshesOnRestore() async throws {
        let expired = SupabaseAuthSession(
            accessToken: "old-token",
            refreshToken: "refresh-token",
            expiresAt: Date().addingTimeInterval(-60),
            user: SupabaseAuthUser(
                id: userA.uuidString.lowercased(),
                email: "reader@example.com",
                username: nil
            )
        )
        let storage = MemorySessionStorage(session: expired)
        AnalyticsStubURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/auth/v1/token")
            XCTAssertEqual(request.url?.query, "grant_type=refresh_token")
            let body = try XCTUnwrap(request.bodyData)
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
            XCTAssertEqual(object["refresh_token"] as? String, "refresh-token")
            return (Self.response(for: request, status: 200, body: Self.sessionJSON()))
        }
        let auth = SupabaseAuthController(
            configuration: SupabaseAuthConfiguration(projectURL: projectURL, apiKey: "anon-key"),
            storage: storage,
            urlSession: AnalyticsStubURLProtocol.session()
        )
        await auth.restore()

        XCTAssertEqual(auth.session?.accessToken, "access-token")
        XCTAssertEqual(storage.session?.accessToken, "access-token")
        let token = await auth.validAccessToken()
        XCTAssertEqual(token, "access-token")
        XCTAssertEqual(AnalyticsStubURLProtocol.requests.count, 1, "a fresh token must not refresh again")
    }

    @MainActor
    func testInvalidCredentialsMapToAReaderFacingError() async throws {
        let auth = SupabaseAuthController(
            configuration: SupabaseAuthConfiguration(projectURL: projectURL, apiKey: "anon-key"),
            storage: MemorySessionStorage(),
            urlSession: AnalyticsStubURLProtocol.session()
        )
        AnalyticsStubURLProtocol.handler = { request in
            (Self.response(
                for: request,
                status: 400,
                body: Data(#"{"error_description":"Invalid login credentials"}"#.utf8)
            ))
        }
        do {
            try await auth.signIn(email: "reader@example.com", password: "wrong-password")
            XCTFail("Expected the sign-in to fail")
        } catch let error as SupabaseAuthError {
            XCTAssertEqual(error, .credentials)
            XCTAssertEqual(error.errorDescription, "El correo o la contraseña no coinciden.")
        }
    }

    @MainActor
    func testSignOutClearsTheStoredSession() async throws {
        let session = SupabaseAuthSession(
            accessToken: "access-token",
            refreshToken: "refresh-token",
            expiresAt: Date().addingTimeInterval(3_600),
            user: SupabaseAuthUser(
                id: userA.uuidString.lowercased(),
                email: "reader@example.com",
                username: "lectora"
            )
        )
        let storage = MemorySessionStorage(session: session)
        AnalyticsStubURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/auth/v1/logout")
            XCTAssertEqual(request.value(forHTTPHeaderField: "apikey"), "anon-key")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer access-token")
            return (Self.response(for: request, status: 204, body: Data()))
        }
        let auth = SupabaseAuthController(
            configuration: SupabaseAuthConfiguration(projectURL: projectURL, apiKey: "anon-key"),
            storage: storage,
            urlSession: AnalyticsStubURLProtocol.session()
        )
        await auth.restore()
        XCTAssertTrue(auth.isSignedIn)
        await auth.signOut()
        XCTAssertNil(auth.session)
        XCTAssertNil(storage.session)
    }

    @MainActor
    func testUnconfiguredSupabaseKeepsGuestReadingAvailable() async throws {
        let auth = SupabaseAuthController(
            configuration: nil,
            storage: MemorySessionStorage(),
            urlSession: AnalyticsStubURLProtocol.session()
        )
        XCTAssertFalse(auth.isConfigured)
        do {
            try await auth.signIn(email: "reader@example.com", password: "secret1")
            XCTFail("Expected notConfigured")
        } catch let error as SupabaseAuthError {
            XCTAssertEqual(error, .notConfigured)
        }
        XCTAssertNil(auth.session)
    }

    // MARK: - Helpers

    /// Polls until `condition` holds, yielding so the flush task can run. The
    /// hold itself is deterministic: `ConsentRequestGate` blocks the request
    /// until the test releases it.
    @MainActor
    private func waitUntil(
        _ description: String,
        timeout: TimeInterval = 2,
        _ condition: () -> Bool
    ) async throws {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() >= deadline {
                XCTFail("Timed out waiting for \(description)")
                return
            }
            try await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    @MainActor
    private func makeService(
        consentGranted: Bool,
        outbox: AnalyticsOutbox? = nil,
        analyticsClient: AnalyticsClient? = nil
    ) async throws -> (SupabaseAuthController, AnalyticsConsentStore, AnalyticsService, URL) {
        let session = SupabaseAuthSession(
            accessToken: "access-token",
            refreshToken: "refresh-token",
            expiresAt: Date().addingTimeInterval(3_600),
            user: SupabaseAuthUser(
                id: userA.uuidString.lowercased(),
                email: "reader@example.com",
                username: nil
            )
        )
        let storage = MemorySessionStorage(session: session)
        if AnalyticsStubURLProtocol.handler == nil {
            AnalyticsStubURLProtocol.handler = { request in
                (Self.response(for: request, status: 200, body: Data("{}".utf8)))
            }
        }
        let auth = SupabaseAuthController(
            configuration: SupabaseAuthConfiguration(projectURL: projectURL, apiKey: "anon-key"),
            storage: storage,
            urlSession: AnalyticsStubURLProtocol.session()
        )
        await auth.restore()

        let defaults = try isolatedDefaults()
        let consent = AnalyticsConsentStore(defaults: defaults)
        consent.setGranted(consentGranted, for: userA)

        let outboxURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("margen-outbox-\(UUID().uuidString).json")
        let resolvedOutbox = outbox ?? AnalyticsOutbox(fileURL: outboxURL)
        let service = AnalyticsService(
            auth: auth,
            consent: consent,
            outbox: resolvedOutbox,
            client: analyticsClient ?? AnalyticsClient(
                configuredURL: "https://backend.example",
                token: "shared-token",
                session: AnalyticsStubURLProtocol.session()
            ),
            defaults: defaults
        )
        service.start()
        // Wait for the launch reconciliation the session change started: the
        // consent row is observed and the one launch event is queued/uploaded
        // before a test records or flushes anything. This replaces the previous
        // fixed 150 ms sleeps, which raced a slow simulator.
        await service.awaitSessionReconciliation()
        return (auth, consent, service, outboxURL)
    }

    @MainActor
    private func isolatedDefaults() throws -> UserDefaults {
        let suite = "margen.tests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        return defaults
    }

    private static func sessionJSON() -> Data {
        let json = """
        {
          "access_token": "access-token",
          "refresh_token": "refresh-token",
          "expires_in": 3600,
          "user": {
            "id": "11111111-1111-4111-8111-111111111111",
            "email": "reader@example.com",
            "user_metadata": { "username": "lectora" }
          }
        }
        """
        return Data(json.utf8)
    }

    static func consentState(granted: Bool, updatedAt: String?) -> Data {
        var consent: [String: Any] = [
            "granted": granted,
            "policyVersion": "2026-12-09",
        ]
        consent["updatedAt"] = updatedAt ?? NSNull()
        return (try? JSONSerialization.data(withJSONObject: ["analyticsConsent": consent])) ?? Data()
    }

    static func conflictState(granted: Bool, updatedAt: String?) -> Data {
        var consent: [String: Any] = [
            "granted": granted,
            "policyVersion": "2026-12-09",
        ]
        consent["updatedAt"] = updatedAt ?? NSNull()
        return (try? JSONSerialization.data(withJSONObject: [
            "error": "El permiso cambió en otro dispositivo.",
            "code": "consent_conflict",
            "analyticsConsent": consent,
        ])) ?? Data()
    }

    /// The stub handler's response and the body it must deliver, paired so every
    /// handler return already carries the JSON body the test intends.
    static func response(for request: URLRequest, status: Int, body: Data) -> (HTTPURLResponse, Data) {
        let response = HTTPURLResponse(
            url: request.url ?? URL(string: "https://example.invalid")!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (response, body)
    }
}

private final class ConsentRequestGate {
    private let lock = NSLock()
    private var holdArmed = false
    private var fetchStarted = false
    private var consentAccepted = false

    /// Arms the gate so the next consent read is held.
    func holdNextFetch() {
        lock.lock()
        defer { lock.unlock() }
        holdArmed = true
        fetchStarted = false
    }

    /// True exactly once: for the read the test asked to hold.
    func shouldHoldFetch() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard holdArmed else { return false }
        holdArmed = false
        fetchStarted = true
        return true
    }

    func hasFetchStarted() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return fetchStarted
    }

    func acceptConsent() {
        lock.lock()
        defer { lock.unlock() }
        consentAccepted = true
    }

    func isConsentAccepted() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return consentAccepted
    }
}

private final class MemorySessionStorage: SupabaseSessionStoring {
    var session: SupabaseAuthSession?

    init(session: SupabaseAuthSession? = nil) {
        self.session = session
    }

    func load() -> SupabaseAuthSession? { session }

    func save(_ session: SupabaseAuthSession) throws {
        self.session = session
    }

    func clear() {
        session = nil
    }
}

/// Deterministic URLProtocol stub: no test reaches Supabase or the backend.
final class AnalyticsStubURLProtocol: URLProtocol {
    /// The handler and request log are touched by the main actor and by the
    /// URL loading thread, so every access goes through one lock instead of
    /// racing the test's setup and teardown.
    private static let stateLock = NSLock()
    private static var storedHandler: ((URLRequest) throws -> (HTTPURLResponse, Data))?
    private static var storedRequests: [URLRequest] = []

    static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))? {
        get {
            stateLock.lock()
            defer { stateLock.unlock() }
            return storedHandler
        }
        set {
            stateLock.lock()
            defer { stateLock.unlock() }
            storedHandler = newValue
        }
    }

    static var requests: [URLRequest] {
        stateLock.lock()
        defer { stateLock.unlock() }
        return storedRequests
    }

    private static func record(_ request: URLRequest) {
        stateLock.lock()
        defer { stateLock.unlock() }
        storedRequests.append(request)
    }

    static func reset() {
        stateLock.lock()
        defer { stateLock.unlock() }
        storedHandler = nil
        storedRequests = []
    }

    /// Request lines like `POST /v1/analytics/consent`, in order.
    static var calls: [String] {
        requests.map { "\($0.httpMethod ?? "GET") \($0.url?.path ?? "")" }
    }

    static func clearRequests() {
        stateLock.lock()
        defer { stateLock.unlock() }
        storedRequests = []
    }

    static func session() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AnalyticsStubURLProtocol.self]
        return URLSession(configuration: configuration)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.record(request)
        let request = self.request
        let handler = Self.handler
        // Deliver off the protocol queue so a test can hold one response while
        // the main actor keeps running. This is the standard async URLProtocol
        // pattern and keeps every existing synchronous handler unchanged.
        DispatchQueue.global(qos: .userInitiated).async {
            guard let handler else {
                self.client?.urlProtocol(self, didFailWithError: URLError(.unsupportedURL))
                return
            }
            do {
                let (response, data) = try handler(request)
                self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
                self.client?.urlProtocol(self, didLoad: data)
                self.client?.urlProtocolDidFinishLoading(self)
            } catch {
                self.client?.urlProtocol(self, didFailWithError: error)
            }
        }
    }

    override func stopLoading() {}
}

private extension URLRequest {
    var bodyData: Data? {
        if let httpBody { return httpBody }
        guard let stream = httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1_024)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}
