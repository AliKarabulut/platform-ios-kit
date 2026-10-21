import XCTest
@testable import AppHost

/// Guest start, launch bootstrap, the single-flight token refresh and the account-standing
/// signals (test plan AUTH-U1, AUTH-U2, REFRESH-U1…U4, SIGNAL-U1).
final class AuthFlowTests: XCTestCase {
    override func tearDown() {
        KitHTTPStub.reset { _ in .json(404, KitHTTPStub.notFoundBody) }
        super.tearDown()
    }

    // MARK: Guest start (AUTH-U1)

    func testGuestStartSendsTheInstallAndRecordsWhetherItResumed() async throws {
        KitHTTPStub.reset { _ in
            .json(200, KitHTTPStub.envelope(KitSessions.authJSON(access: "a1", refresh: "r1", resumed: true)))
        }
        let relay = GuestStartRelay()
        let client = GuestAuthClient(
            apiClient: try KitHTTPStub.client(), appVersion: "2.0.0", buildNumber: "77", guestStarts: relay
        )
        let session = try await client.startGuest(installID: try XCTUnwrap(InstallID(rawValue: "install-9")))

        XCTAssertEqual(session.accessToken, "a1")
        XCTAssertEqual(session.deviceId, "install-9")
        XCTAssertEqual(session.user.kind, .guest)
        let request = try XCTUnwrap(KitHTTPStub.requests("POST", "/auth/guest").first)
        XCTAssertNil(request.headers["Authorization"])
        XCTAssertNil(request.headers["Idempotency-Key"])
        let device = try XCTUnwrap(request.json["device"] as? [String: Any])
        XCTAssertEqual(device["device_id"] as? String, "install-9")
        XCTAssertEqual(device["platform"] as? String, "ios")
        XCTAssertEqual(device["app_version"] as? String, "2.0.0")
        XCTAssertEqual(device["build_number"] as? String, "77")
        XCTAssertEqual(device["brand"] as? String, "Apple")
        let resumed = await relay.take()
        XCTAssertEqual(resumed, true)
        let again = await relay.take()
        XCTAssertNil(again, "a start is reported once")
    }

    func testDeviceLocaleIsNormalised() {
        XCTAssertEqual(DeviceLocale.normalized("de_DE"), "de-DE")
        XCTAssertEqual(DeviceLocale.normalized("tr"), "tr")
        XCTAssertEqual(DeviceLocale.normalized("zh-Hans-CN"), "zh")
        XCTAssertEqual(DeviceLocale.normalized(""), "en")
        XCTAssertEqual(DeviceLocale.normalized(nil), "en")
    }

    // MARK: Bootstrap (AUTH-U2)

    func testBootstrapUsesTheStoredSessionWithoutStartingAGuest() async throws {
        let starts = Observed()
        let bootstrapper = AuthBootstrapper(
            loadSession: { KitSessions.session(access: "stored") },
            saveSession: { _ in starts.append("save") },
            loadInstallID: { InstallID(rawValue: "install-1")! },
            startGuest: { _ in starts.append("start"); return KitSessions.session() }
        )
        let session = try await bootstrapper.bootstrap()
        XCTAssertEqual(session.accessToken, "stored")
        XCTAssertTrue(starts.values.isEmpty)
    }

    func testBootstrapWithoutASessionStartsAndSavesAGuest() async throws {
        let calls = Observed()
        let bootstrapper = AuthBootstrapper(
            loadSession: { nil },
            saveSession: { calls.append("save:\($0.accessToken)") },
            loadInstallID: { InstallID(rawValue: "install-1")! },
            startGuest: { calls.append("start:\($0.rawValue)"); return KitSessions.session(access: "new") }
        )
        let session = try await bootstrapper.bootstrap()
        XCTAssertEqual(session.accessToken, "new")
        XCTAssertEqual(calls.values, ["start:install-1", "save:new"])
    }

    func testBootstrapRefusesASessionForAnotherDeviceAndPropagatesFailures() async throws {
        let saves = Observed()
        let mismatched = AuthBootstrapper(
            loadSession: { nil },
            saveSession: { _ in saves.append("save") },
            loadInstallID: { InstallID(rawValue: "install-1")! },
            startGuest: { _ in KitSessions.session(device: "install-2") }
        )
        do {
            _ = try await mismatched.bootstrap()
            XCTFail("expected a refusal")
        } catch {
            XCTAssertEqual(error as? AuthBootstrapError, .mismatchedDeviceID)
        }
        XCTAssertTrue(saves.values.isEmpty)

        let offline = AuthBootstrapper(
            loadSession: { nil },
            saveSession: { _ in saves.append("save") },
            loadInstallID: { InstallID(rawValue: "install-1")! },
            startGuest: { _ in throw APIClientError.transport(.notConnectedToInternet) }
        )
        do {
            _ = try await offline.bootstrap()
            XCTFail("expected a transport failure")
        } catch {
            XCTAssertEqual(error as? APIClientError, .transport(.notConnectedToInternet))
        }
        XCTAssertTrue(saves.values.isEmpty)
    }

    // MARK: Refresh (REFRESH-U1…U4)

    private struct Probe: Decodable, Sendable {
        let ok: Bool
    }

    /// An `APIClient` whose 401s go through a real `AuthRefreshCoordinator` over an in-memory
    /// Keychain holding `stored`.
    private func refreshingClient(
        stored: PersistedAuthSession,
        invalidated: Observed
    ) async throws -> (APIClient, AuthSessionPersistence) {
        let persistence = AuthSessionPersistence(store: InMemoryKeychain(), namespace: KitSessions.namespace)
        try await persistence.save(stored)
        let bare = try KitHTTPStub.client(accessToken: { try await persistence.load()?.accessToken })
        let coordinator = AuthRefreshCoordinator(
            apiClient: bare, persistence: persistence,
            onSessionInvalidated: { invalidated.append($0.rawValue) }
        )
        let client = try KitHTTPStub.client(
            accessToken: { try await persistence.load()?.accessToken },
            refreshGateway: coordinator
        )
        return (client, persistence)
    }

    /// `/probe` answers 401 to any token but `new`; `/auth/refresh` answers `refresh`.
    private func serve(refresh: @escaping @Sendable () -> KitHTTPStub.Answer) {
        KitHTTPStub.reset { request in
            if request.path == "/auth/refresh" { return refresh() }
            return request.bearer == "new"
                ? .json(200, KitHTTPStub.envelope(#"{"ok":true}"#))
                : .json(401, KitHTTPStub.error("AUTH_TOKEN_EXPIRED"))
        }
    }

    func testOne401RefreshesOnceRotatesTheSessionAndRetries() async throws {
        serve { .json(200, KitHTTPStub.envelope(KitSessions.authJSON(access: "new", refresh: "refresh-2"))) }
        let invalidated = Observed()
        let (client, persistence) = try await refreshingClient(stored: KitSessions.session(), invalidated: invalidated)

        let probe = try await client.send(APIRequest(endpoint: APIEndpoint<Probe>(path: "/probe")))

        XCTAssertTrue(probe.ok)
        XCTAssertEqual(KitHTTPStub.requests("GET", "/probe").map(\.bearer), ["old", "new"])
        let refresh = try XCTUnwrap(KitHTTPStub.requests("POST", "/auth/refresh").first)
        XCTAssertEqual(refresh.json["refresh_token"] as? String, "refresh-1")
        XCTAssertEqual(refresh.json["device_id"] as? String, "install-1")
        let rotated = try await persistence.load()
        XCTAssertEqual(rotated?.accessToken, "new")
        XCTAssertEqual(rotated?.refreshToken, "refresh-2")
        XCTAssertEqual(rotated?.deviceId, "install-1", "the device id is kept from the stored session")
        XCTAssertTrue(invalidated.values.isEmpty)
    }

    func testParallel401sShareASingleRefresh() async throws {
        serve {
            .json(200, KitHTTPStub.envelope(KitSessions.authJSON(access: "new", refresh: "refresh-2")), delayMilliseconds: 150)
        }
        let (client, _) = try await refreshingClient(stored: KitSessions.session(), invalidated: Observed())

        try await withThrowingTaskGroup(of: Bool.self) { group in
            for _ in 0 ..< 5 {
                group.addTask { try await client.send(APIRequest(endpoint: APIEndpoint<Probe>(path: "/probe"))).ok }
            }
            for try await ok in group { XCTAssertTrue(ok) }
        }

        XCTAssertEqual(KitHTTPStub.requests("POST", "/auth/refresh").count, 1)
        XCTAssertEqual(KitHTTPStub.requests("GET", "/probe").filter { $0.bearer == "new" }.count, 5)
    }

    func testATerminalRefreshFailureClearsTheSessionAndReportsItsKind() async throws {
        serve { .json(401, KitHTTPStub.error("REFRESH_TOKEN_INVALID")) }
        let invalidated = Observed()
        let registered = KitSessions.session(user: KitSessions.user(kind: .registered))
        let (client, persistence) = try await refreshingClient(stored: registered, invalidated: invalidated)

        do {
            _ = try await client.send(APIRequest(endpoint: APIEndpoint<Probe>(path: "/probe")))
            XCTFail("expected the refresh failure")
        } catch let error as BackendAPIError {
            XCTAssertEqual(error.code, "REFRESH_TOKEN_INVALID")
        }
        let cleared = try await persistence.load()
        XCTAssertNil(cleared)
        XCTAssertEqual(invalidated.values, ["registered"])
    }

    func testAnOfflineRefreshFailsTheRequestButKeepsTheSession() async throws {
        serve { .failure(.notConnectedToInternet) }
        let invalidated = Observed()
        let (client, persistence) = try await refreshingClient(stored: KitSessions.session(), invalidated: invalidated)

        do {
            _ = try await client.send(APIRequest(endpoint: APIEndpoint<Probe>(path: "/probe")))
            XCTFail("expected offline")
        } catch {
            XCTAssertEqual(error as? APIClientError, .transport(.notConnectedToInternet))
        }
        let kept = try await persistence.load()
        XCTAssertEqual(kept?.accessToken, "old")
        XCTAssertTrue(invalidated.values.isEmpty)
    }

    func testARefreshAlreadyDoneByAnotherRequestIsNotRepeated() async throws {
        serve { .json(500, KitHTTPStub.error("INTERNAL_ERROR")) }
        let persistence = AuthSessionPersistence(store: InMemoryKeychain(), namespace: KitSessions.namespace)
        try await persistence.save(KitSessions.session(access: "new"))
        let coordinator = AuthRefreshCoordinator(apiClient: try KitHTTPStub.client(), persistence: persistence)

        let token = try await coordinator.freshAccessToken(after: "old")

        XCTAssertEqual(token, "new")
        XCTAssertTrue(KitHTTPStub.requests("POST", "/auth/refresh").isEmpty)
    }

    // MARK: Atomic stored-user updates

    func testDelayedUserUpdateCannotRestoreAReplacedAccount() async throws {
        let persistence = AuthSessionPersistence(store: InMemoryKeychain(), namespace: KitSessions.namespace)
        try await persistence.save(KitSessions.session(user: KitSessions.user(id: "old-user")))
        let replacement = KitSessions.session(access: "replacement-access", refresh: "replacement-refresh",
            user: KitSessions.user(id: "new-user"))
        try await persistence.save(replacement)

        try await persistence.updateUser(userID: "old-user") {
            $0.replacingAvatarURL("https://media.example.test/old-account.webp")
        }

        let stored = try await persistence.load()
        XCTAssertEqual(stored, replacement, "a delayed response must not persist the previous account")
    }

    func testUserUpdateMergesIntoFreshTokensAndAcceptsANullAvatar() async throws {
        let persistence = AuthSessionPersistence(store: InMemoryKeychain(), namespace: KitSessions.namespace)
        let user = KitSessions.user().replacingAvatarURL("https://media.example.test/previous.webp")
        try await persistence.save(KitSessions.session(access: "refreshed-access", refresh: "refreshed-refresh", user: user))

        try await persistence.updateUser(userID: user.id) { $0.replacingAvatarURL(nil) }

        let loaded = try await persistence.load()
        let stored = try XCTUnwrap(loaded)
        XCTAssertEqual(stored.accessToken, "refreshed-access")
        XCTAssertEqual(stored.refreshToken, "refreshed-refresh")
        XCTAssertEqual(stored.user.id, user.id)
        XCTAssertNil(stored.user.avatarUrl, "a server-authoritative null clears the previous image")
        XCTAssertEqual(stored.user.locale, user.locale)
        XCTAssertEqual(stored.user.onboardingCompleted, user.onboardingCompleted)
    }

    // MARK: Standing signals (SIGNAL-U1)

    private func refusal(_ code: String, _ data: [String: JSONValue]) -> BackendAPIError {
        BackendAPIError(statusCode: 403, code: code, messageKey: "", fieldErrors: [], data: data)
    }

    func testStandingAndRegistrationBlockRefusalsBecomeSignals() throws {
        let standing = AccountStandingSignal(refusal("ACCOUNT_STANDING", [
            "kind": .string("suspended"), "sanction_id": .string("s1"), "reason": .string("spam"),
            "ends_at": .string("2026-11-01T00:00:00.000Z"), "actions": .array([.string("support"), .string("dance")]),
        ]))
        guard case let .standing(parsed)? = standing, let parsed else { return XCTFail("expected a standing") }
        XCTAssertEqual(parsed.kind, .suspended)
        XCTAssertEqual(parsed.sanctionId, "s1")
        XCTAssertEqual(parsed.actions, [.support], "an unknown action is dropped")
        XCTAssertTrue(AccountStandingParsing.isComplete(parsed))

        let partial = AccountStandingSignal(refusal("ACCOUNT_STANDING", ["kind": .string("banned"), "sanction_id": .string("s2")]))
        guard case let .standing(bare)? = partial, let bare else { return XCTFail("expected a standing") }
        XCTAssertFalse(AccountStandingParsing.isComplete(bare), "a bare 403 asks for the full standing")

        let block = AccountStandingSignal(refusal("ACCOUNT_REGISTRATION_BLOCKED", [
            "kind": .string("banned"), "sanction_id": .string("s3"),
        ]))
        XCTAssertEqual(block, .block(RegistrationBlock(kind: .banned, sanctionID: "s3", reason: "other", endsAt: nil, actions: [.support])))

        XCTAssertNil(AccountStandingSignal(refusal("ACCOUNT_REGISTRATION_BLOCKED", ["kind": .string("warning"), "sanction_id": .string("s")])))
        XCTAssertNil(AccountStandingSignal(refusal("FORBIDDEN", [:])))
    }

    func testRefusalsFromAnyClientReachTheSignalStream() async throws {
        KitHTTPStub.reset { _ in
            .json(403, KitHTTPStub.error("ACCOUNT_STANDING", data: #"{"kind":"warning","sanction_id":"w1","reason":"spam","actions":["acknowledge"]}"#))
        }
        let signals = AccountStandingSignals()
        let client = try KitHTTPStub.client(errorObserver: { signals.observe($0) })
        _ = try? await client.send(APIRequest(endpoint: APIEndpoint<NoContent>(path: "/anything")))

        var iterator = signals.stream.makeAsyncIterator()
        let signal = await iterator.next()
        guard case let .standing(standing)? = signal else { return XCTFail("expected a standing signal") }
        XCTAssertEqual(standing?.kind, .warning)
        XCTAssertEqual(standing?.actions, [.acknowledge])
    }

    func testASuspensionBlockLapsesAtItsEnd() {
        let block = RegistrationBlock(kind: .suspended, sanctionID: "s", reason: "spam", endsAt: "2026-10-01T00:00:00.000Z", actions: [.support])
        XCTAssertTrue(block.hasLapsed(now: Date(timeIntervalSince1970: 1_800_000_000)))
        XCTAssertFalse(block.hasLapsed(now: Date(timeIntervalSince1970: 1_700_000_000)))
        let ban = RegistrationBlock(kind: .banned, sanctionID: "s", reason: "spam", endsAt: "2026-10-01T00:00:00.000Z", actions: [.support])
        XCTAssertFalse(ban.hasLapsed(now: Date(timeIntervalSince1970: 1_800_000_000)), "a ban never lapses")
    }
}
