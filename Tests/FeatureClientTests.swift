import XCTest
@testable import AppHost

/// The kit's feature clients over the HTTP fake: their request shapes (paths, query, bodies) and
/// how they read answers and refusals — level assessment, onboarding, notifications, support /
/// reports, and the legal document store with its cached copy (test plan § 8, LEGAL-U1).
final class FeatureClientTests: XCTestCase {
    override func tearDown() {
        KitHTTPStub.reset { _ in .json(404, KitHTTPStub.notFoundBody) }
        super.tearDown()
    }

    private static let attempt = """
    {"id":"at1","status":"in_progress","assessment_key":"cefr","language":"en","answered":0,"max_items":2,
     "started_at":"2026-10-16T10:00:00.000Z","completed_at":null,
     "item":{"position":1,"type":"vocabulary","instruction_key":"i","passage":null,"stem":"She was ___.",
       "options":[{"id":"o1","text":"surprised"},{"id":"o2","text":"surprising"}]},
     "result":null}
    """

    // MARK: Level assessment

    func testTheLevelTestStartsWithATrimmedClaimAndAnswersByPosition() async throws {
        KitHTTPStub.reset { request in
            switch (request.method, request.path) {
            case ("GET", "/level-assessment"):
                .json(200, KitHTTPStub.envelope("""
                {"available":true,"assessment":null,"attempts_remaining":2,"current":null,"latest_result":null}
                """))
            default:
                .json(200, KitHTTPStub.envelope(Self.attempt))
            }
        }
        let client = LevelAssessmentClient(apiClient: try KitHTTPStub.client())

        let status = try await client.status()
        XCTAssertTrue(status.available)
        XCTAssertEqual(status.attemptsRemaining, 2)

        let started = try await client.start(claimedLevel: "  B1 ")
        XCTAssertEqual(started.item?.options.count, 2)
        _ = try await client.start(claimedLevel: "  ")
        let starts = KitHTTPStub.requests("POST", "/level-assessment/attempts")
        XCTAssertEqual(starts.first?.json["claimed_level"] as? String, "B1")
        XCTAssertNil(starts.last?.body, "a blank claim sends no body")

        _ = try await client.answer(attemptID: "at1", position: 1, optionID: "o2")
        let answer = KitHTTPStub.requests("POST", "/level-assessment/attempts/at1/answers").first?.json
        XCTAssertEqual(answer?["position"] as? Int, 1)
        XCTAssertEqual(answer?["option_id"] as? String, "o2")
    }

    // MARK: Live audience

    func testAnAccountNameIsLimitedToTheServersFortyCodePoints() {
        XCTAssertEqual(AccountName.maxLength, 40)
        XCTAssertEqual(AccountName.limited("guest123456"), "guest123456")
        let forty = String(repeating: "a", count: 40)
        XCTAssertEqual(AccountName.limited(forty + "bc"), forty)
        XCTAssertEqual(AccountName.limited(String(repeating: "ğ", count: 45)).count, 40)
        // A flag is two code points: it is kept whole or not at all.
        let flagged = AccountName.limited(String(repeating: "a", count: 39) + "🇹🇷")
        XCTAssertEqual(flagged, String(repeating: "a", count: 39))
        XCTAssertEqual(AccountName.limited(String(repeating: "a", count: 38) + "🇹🇷x"), String(repeating: "a", count: 38) + "🇹🇷")
    }

    func testTheLiveAudienceAsksForItsAreaAndKeepsAMissingNumberMissing() async throws {
        KitHTTPStub.reset { request in
            switch request.query["area"] {
            case "games":
                .json(200, KitHTTPStub.envelope(#"{"area":"games","online":null,"as_of":null}"#))
            default:
                .json(200, KitHTTPStub.envelope(#"{"area":"app","online":40,"as_of":"2026-10-19T10:15:00.000Z"}"#))
            }
        }
        let client = LiveAudienceClient(apiClient: try KitHTTPStub.client())

        let app = try await client.audience(.app)
        XCTAssertEqual(app.area, .app)
        XCTAssertEqual(app.online, 40)
        XCTAssertNotNil(app.asOf)
        let games = try await client.audience(.games)
        XCTAssertEqual(games, .unknown(.games))
        XCTAssertEqual(KitHTTPStub.requests("GET", "/live-audience").map { $0.query["area"] }, ["app", "games"])
    }

    // MARK: Onboarding

    func testTheScaleIsRankedAndTheLanguageSearchIsNormalised() async throws {
        KitHTTPStub.reset { request in
            switch request.path {
            case "/levels":
                .json(200, KitHTTPStub.envelope("""
                {"items":[{"key":"B1","rank":3,"name_key":"b1","description_key":"b1d"},
                          {"key":"A1","rank":1,"name_key":"a1","description_key":"a1d"},
                          {"key":"A2","rank":2,"name_key":"a2","description_key":"a2d"}]}
                """))
            default:
                .json(200, KitHTTPStub.envelope("""
                {"items":[{"code":"tr","name":"Turkish","native_name":"Türkçe","popular":true}],
                 "pagination":{"page":2,"limit":50,"total":51,"pages":2,"has_next":false,"has_prev":true}}
                """))
            }
        }
        let client = OnboardingClient(apiClient: try KitHTTPStub.client())
        let scale = try await client.levelScale()
        XCTAssertEqual(scale.map(\.key), ["A1", "A2", "B1"])

        let page = try await client.translationLanguages(page: 0, query: "  türk  ")
        XCTAssertEqual(page.items.first?.nativeName, "Türkçe")
        XCTAssertTrue(page.pagination.hasPrev)
        let query = KitHTTPStub.requests("GET", "/translation/languages").first?.query
        XCTAssertEqual(query?["page"], "1", "a page below one asks the first")
        XCTAssertEqual(query?["limit"], "50")
        XCTAssertEqual(query?["q"], "türk")

        _ = try await client.translationLanguages(page: 1, query: String(repeating: "x", count: 80))
        XCTAssertEqual(KitHTTPStub.requests("GET", "/translation/languages").last?.query["q"]?.count, 64)
        _ = try await client.translationLanguages(page: 1, query: "   ")
        XCTAssertNil(KitHTTPStub.requests("GET", "/translation/languages").last?.query["q"])
    }

    func testCompletionIsCheckedBeforeSendingAndRefusalsAreNamed() async throws {
        KitHTTPStub.reset { _ in .json(400, KitHTTPStub.error("TRANSLATION_LANGUAGE_IS_READING_LANGUAGE")) }
        let client = OnboardingClient(apiClient: try KitHTTPStub.client())
        let context = OnboardingSubmissionContext(appLocale: "en-US", deviceLocale: "en-US", timezone: nil)

        await assertFailure(.readingLevelRequired) {
            _ = try await client.complete(draft: OnboardingDraft(), context: context)
        }
        await assertFailure(.invalidDailyGoal) {
            _ = try await client.complete(draft: OnboardingDraft(readingLevel: "A2", dailyGoalMinutes: 241), context: context)
        }
        await assertFailure(.levelAssessmentAttemptRequired) {
            _ = try await client.complete(
                draft: OnboardingDraft(readingLevel: "A2", readingLevelSource: .levelAssessment), context: context
            )
        }
        XCTAssertTrue(KitHTTPStub.requests.isEmpty, "a draft the server would refuse is never sent")

        await assertFailure(.translationLanguageIsReadingLanguage) {
            _ = try await client.complete(
                draft: OnboardingDraft(readingLevel: "A2", translationLanguage: "en"), context: context
            )
        }
        let body = KitHTTPStub.requests("POST", "/users/me/onboarding").first?.json ?? [:]
        XCTAssertEqual(body["app_locale"] as? String, "en")
        XCTAssertEqual(body["schema_version"] as? Int, 1)

        KitHTTPStub.reset { _ in .failure(.notConnectedToInternet) }
        await assertFailure(.network) {
            _ = try await client.complete(draft: OnboardingDraft(readingLevel: "A2"), context: context)
        }
    }

    private func assertFailure(
        _ expected: OnboardingFailure, file: StaticString = #filePath, line: UInt = #line,
        _ body: () async throws -> Void
    ) async {
        do {
            try await body()
            XCTFail("expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? OnboardingFailure, expected, file: file, line: line)
        }
    }

    // MARK: Notifications

    func testPreferencesReadTheSwitchesAndAreWrittenWithPut() async throws {
        KitHTTPStub.reset { request in
            .json(200, KitHTTPStub.envelope(request.path == "/devices/install-7"
                ? #"{"push_enabled":false}"#
                : """
                {"streak_reminder":true,"review_reminder":false,"reading_reminder":true,
                 "quiet_hours":{"start":"23:00","end":"07:00"},"available_switches":["streak_reminder"]}
                """))
        }
        let client = NotificationsClient(apiClient: try KitHTTPStub.client(), deviceID: { "install-7" })
        var preferences = try await client.preferences()
        XCTAssertFalse(preferences.reviewReminder)
        XCTAssertEqual(preferences.availableSwitches, ["streak_reminder"])
        XCTAssertNotNil(preferences.quietHours)

        preferences.reviewReminder = true
        _ = try await client.updatePreferences(preferences)
        let put = try XCTUnwrap(KitHTTPStub.requests("PUT", "/notifications/preferences").first)
        XCTAssertEqual(put.json["review_reminder"] as? Bool, true)
        XCTAssertNil(put.json["available_switches"], "the server's list is never written back")
        XCTAssertNil(put.headers["Idempotency-Key"])

        let enabled = try await client.setDevicePushEnabled(false)
        XCTAssertFalse(enabled)
        XCTAssertEqual(KitHTTPStub.requests("PATCH", "/devices/install-7").first?.json["push_enabled"] as? Bool, false)
    }

    func testMarkingReadRefusesAnEmptyOrRepeatedSelection() async throws {
        let client = NotificationsClient(apiClient: try KitHTTPStub.client())
        for ids in [[], ["a", "a"], Array(repeating: "x", count: 101).enumerated().map { "\($0.offset)" }] {
            do {
                _ = try await client.markRead(ids: ids)
                XCTFail("expected a refusal for \(ids.count) ids")
            } catch {
                XCTAssertTrue(error is NotificationValidationError)
            }
        }
        XCTAssertTrue(KitHTTPStub.requests.isEmpty)
    }

    // MARK: Support and reports

    func testReportsAskTheirReasonsAndSendTheRequest() async throws {
        KitHTTPStub.reset { request in
            .json(200, KitHTTPStub.envelope(request.method == "GET"
                ? #"{"target_type":"vocabulary_item","reasons":[{"key":"wrong_meaning","message_required":false},{"key":"other","message_required":true}]}"#
                : #"{"report_id":"r1","status":"open","duplicate":false,"created_at":"2026-10-17T09:30:00.000Z"}"#))
        }
        let client = SupportClient(apiClient: try KitHTTPStub.client())
        let reasons = try await client.reportReasons(for: .vocabularyItem)
        XCTAssertEqual(reasons.reasons.map(\.key), ["wrong_meaning", "other"])
        XCTAssertTrue(reasons.reasons[1].messageRequired)
        XCTAssertEqual(KitHTTPStub.requests("GET", "/reports/reasons").first?.query["target_type"], "vocabulary_item")

        let receipt = try await client.createReport(CreateReportRequest(
            targetType: .vocabularyItem, targetID: "item-1", location: nil, reason: "other",
            message: "Typo", selection: nil
        ))
        XCTAssertEqual(receipt.reportID, "r1")
        let body = KitHTTPStub.requests("POST", "/reports").first?.json ?? [:]
        XCTAssertEqual(body["target_type"] as? String, "vocabulary_item")
        XCTAssertEqual(body["target_id"] as? String, "item-1")
        XCTAssertEqual(body["message"] as? String, "Typo")
    }

    func testATicketTooShortIsRefusedBeforeSending() async throws {
        let client = SupportClient(apiClient: try KitHTTPStub.client())
        let short = SupportTicketDraft(
            topic: .contact, requestKind: nil, message: "  too short ", appVersion: "2.0.0", diagnosticsSurface: nil
        )
        do {
            _ = try await client.createTicket(short)
            XCTFail("expected a refusal")
        } catch {
            XCTAssertEqual(error as? SupportValidationError, .invalidTicket)
        }
        XCTAssertTrue(KitHTTPStub.requests.isEmpty)
    }

    // MARK: Legal document store

    private static func legal(_ title: String) -> String {
        KitHTTPStub.envelope(##"{"doc":"terms","locale":"en","version":"3","title":"\##(title)","body":"# Terms"}"##)
    }

    @MainActor
    private func legalStore(_ folder: URL) -> LegalDocumentStore {
        LegalDocumentStore(
            kind: .terms, requestedLocale: "en",
            client: LegalDocumentClient(origin: URL(string: "http://kit.test")!, appID: "host-app", session: KitHTTPStub.session()),
            persistence: LegalDocumentPersistence(directoryURL: folder)
        )
    }

    @MainActor
    private func settle(_ store: LegalDocumentStore) async {
        let deadline = Date().addingTimeInterval(2)
        while [.idle, .loading].contains(store.state), Date() < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @MainActor
    func testALegalDocumentIsCachedRevalidatedAndRemovedWhenUnpublished() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("legal-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }

        KitHTTPStub.reset { _ in .json(200, Self.legal("Terms v3")) }
        let first = legalStore(folder)
        first.load()
        await settle(first)
        guard case let .document(document) = first.state else { return XCTFail("expected the document, got \(first.state)") }
        XCTAssertEqual(document.title, "Terms v3")
        XCTAssertEqual(KitHTTPStub.requests.first?.headers["X-App-ID"], "host-app")

        // The server answers 304: the cached copy is shown.
        KitHTTPStub.reset { _ in .json(304, "") }
        let cached = legalStore(folder)
        cached.load()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(cached.state, .document(document))

        // Offline: the cached copy stays.
        KitHTTPStub.reset { _ in .failure(.notConnectedToInternet) }
        let offline = legalStore(folder)
        offline.load()
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(offline.state, .document(document))

        // 404: unpublished, and the copy is forgotten.
        KitHTTPStub.reset { _ in .json(404, KitHTTPStub.notFoundBody) }
        let removed = legalStore(folder)
        removed.load()
        let deadline = Date().addingTimeInterval(2)
        while removed.state != .unpublished, Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertEqual(removed.state, .unpublished)

        KitHTTPStub.reset { _ in .failure(.notConnectedToInternet) }
        let empty = legalStore(folder)
        empty.load()
        await settle(empty)
        XCTAssertEqual(empty.state, .failed, "without a copy an offline read fails")
    }
}
