import Foundation
import XCTest
@testable import AppHost

/// The fixes carried over from the first app's own copy of these files (docs/QUIZREAD-SYNC-*.md):
/// quiet hours, the paywall's Plus and onboarding rules, trial eligibility, activity held over a
/// dropped socket, and the notification translation namespace.
@MainActor
final class SharedFixesTests: XCTestCase {
    // MARK: Notifications

    func testDefaultPreferencesHaveQuietHoursAndAClearedWindowIsSentAsNull() async throws {
        XCTAssertEqual(NotificationPreferences.defaults.quietHours?.start, "23:00")
        XCTAssertEqual(NotificationPreferences.defaults.quietHours?.end, "07:00")

        KitHTTPStub.reset { _ in
            .json(200, KitHTTPStub.envelope(
                #"{"streak_reminder":true,"review_reminder":true,"reading_reminder":true,"quiet_hours":null}"#
            ))
        }
        let client = NotificationsClient(apiClient: try KitHTTPStub.client())
        var preferences = NotificationPreferences.defaults
        preferences.quietHours = nil
        _ = try await client.updatePreferences(preferences)
        let put = try XCTUnwrap(KitHTTPStub.requests("PUT", "/notifications/preferences").first)
        XCTAssertTrue(put.json.keys.contains("quiet_hours"), "the nullable field is always present")
        XCTAssertTrue(put.json["quiet_hours"] is NSNull)
    }

    // MARK: Paywall

    func testOnboardingNeverOpensThePaywallAndAPlusReaderSkipsAnAutomaticOne() {
        let presenter = PaywallPresenter(coordinator: BottomSheetCoordinator())
        XCTAssertEqual(presenter.present(source: .onboarding), .ignored)
        XCTAssertEqual(presenter.phase, .closed)

        var skipped: [PaywallSource] = []
        presenter.isPlus = { true }
        presenter.onSkippedForPlus = { skipped.append($0) }
        XCTAssertEqual(presenter.present(source: .quotaStudy), .ignored)
        XCTAssertEqual(skipped, [.quotaStudy], "the app refreshes an entitlement the gate saw as Free")
        XCTAssertEqual(presenter.present(source: .profile), .opened, "the reader may still open it")
    }

    // MARK: Store plans

    func testOnlyAProductTheStoreCallsIneligibleLosesItsTrial() {
        func quote(_ id: String, trial: Int) -> StorePackageQuote {
            StorePackageQuote(
                packageID: id, packageTypePlan: nil, productID: id, price: "1",
                pricePerMonth: nil, pricePerMonthText: nil, trialDays: trial
            )
        }
        let quotes = [quote("a", trial: 7), quote("b", trial: 7), quote("c", trial: 0)]
        let result = StorePlanCatalog.quotes(quotes, withoutTrialFor: ["b", "c"])
        XCTAssertEqual(result.map(\.trialDays), [7, 0, 0])
    }

    // MARK: Activity

    func testAnActionTheSocketCannotTakeIsHeldAndSentWithItsOwnTime() {
        let socket = Socket()
        let clock = TestClock(Date(timeIntervalSince1970: 1_000))
        let tracker = ActivityTracker(emit: { socket.take($0) }, now: { clock.now })

        tracker.enter(TrackedRoute(.home))
        tracker.action(.appStart, props: ["cold": .bool(true)])
        XCTAssertTrue(socket.sent.isEmpty)

        clock.now = clock.now.addingTimeInterval(5)
        socket.connected = true
        tracker.socketConnected()
        XCTAssertEqual(socket.sent.map(\.name), ["activity:action", "activity:enter"])
        XCTAssertTrue(Self.text(socket.sent[0]).contains(ActivityPayload.timestamp(Date(timeIntervalSince1970: 1_000))))

        // A dropped socket loses the server's screen: the next connect enters it again.
        socket.sent.removeAll()
        tracker.socketDisconnected()
        tracker.socketConnected()
        XCTAssertEqual(socket.sent.map(\.name), ["activity:enter"])
    }

    func testAnOverlayEndsWithTheAppAndOpensAgainOnReturn() {
        let socket = Socket()
        socket.connected = true
        let tracker = ActivityTracker(emit: { socket.take($0) })
        tracker.enter(TrackedRoute(.home))
        tracker.enterOverlay(TrackedRoute(.paywall))
        socket.sent.removeAll()

        tracker.appBackgrounded()
        tracker.suspendOverlay()
        XCTAssertTrue(socket.sent.contains { $0.name == "activity:leave" && Self.text($0).contains("paywall") })

        socket.sent.removeAll()
        tracker.resumeOverlay()
        XCTAssertTrue(socket.sent.contains { $0.name == "activity:enter" && Self.text($0).contains("paywall") })

        socket.sent.removeAll()
        tracker.leaveOverlay(TrackedRoute(.paywall))
        XCTAssertTrue(socket.sent.contains { $0.name == "activity:leave" && Self.text($0).contains("paywall") })
    }

    // MARK: Translations

    func testTheNotificationNamespaceIsAskedForByNameAndStoredApart() async throws {
        KitHTTPStub.reset { _ in
            .json(200, KitHTTPStub.envelope(
                #"{"locale":"tr","etag":"n-v1","translations":{"notification":{"daily_goal":{"title":"Hedef"}}}}"#
            ))
        }
        let client = TranslationBundleClient(
            origin: URL(string: "http://kit.test")!, appID: "host-app", session: KitHTTPStub.session()
        )
        let result = try await client.namespaced(TranslationNamespace.notification).fetch(locale: "tr", etag: nil)
        let request = try XCTUnwrap(KitHTTPStub.requests.first)
        XCTAssertEqual(request.query["namespace"], "notification")
        guard case let .modified(bundle) = result else { return XCTFail("expected a bundle") }
        XCTAssertEqual(bundle.string(for: "notification.daily_goal.title"), "Hedef")

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let app = TranslationBundlePersistence(directoryURL: directory)
        try await app.namespaced(TranslationNamespace.notification).save(bundle)
        let loaded = try await app.namespaced(TranslationNamespace.notification).load(locale: "tr")
        XCTAssertEqual(loaded?.etag, "n-v1")
        let appBundle = try await app.load(locale: "tr")
        XCTAssertNil(appBundle, "the app's own strings keep their file")
    }

    private final class Socket {
        var connected = false
        var sent: [RealtimeClientEvent] = []

        func take(_ event: RealtimeClientEvent) -> Bool {
            guard connected else { return false }
            sent.append(event)
            return true
        }
    }

    private nonisolated final class TestClock: @unchecked Sendable {
        private let lock = NSLock()
        private var value: Date
        init(_ value: Date) { self.value = value }
        var now: Date {
            get { lock.withLock { value } }
            set { lock.withLock { value = newValue } }
        }
    }

    private static func text(_ event: RealtimeClientEvent) -> String {
        String(describing: event.payload)
    }
}
