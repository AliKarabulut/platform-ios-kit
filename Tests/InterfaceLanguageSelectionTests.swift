import XCTest
@testable import AppHost

/// Backend-first language changes, failures, cancellation and concurrent requests. The fake
/// holds a response explicitly, so the tests do not depend on sleeps or a running server.
@MainActor
final class InterfaceLanguageSelectionTests: XCTestCase {
    func testDeviceChoiceCommitsOnlyAfterTheBackendAcceptsItsOfferedLanguage() async throws {
        let client = LanguageSelectionClient()
        let store = InterfaceLocalesStore(client: client)
        await store.load(client: client)
        var committed: String?
        let task = Task { @MainActor in
            try await store.savePreference(AppLanguagePreference.system, deviceLanguage: "ja-JP") { committed = $0 }
        }
        await client.waitForRequest()
        XCTAssertNil(committed, "the visible language and its direction must not change while saving")
        XCTAssertTrue(store.isSaving)
        let requested = await client.requested
        XCTAssertEqual(requested, ["en"], "unsupported device language uses the offered default")
        await client.finish()
        let accepted = try await task.value
        XCTAssertEqual(accepted, "en")
        XCTAssertEqual(committed, AppLanguagePreference.system, "keep following this device, not a fixed fallback")
        XCTAssertFalse(store.isSaving)
    }

    func testAFailedSavePreservesTheDeviceChoiceAndAllowsRetry() async throws {
        let client = LanguageSelectionClient()
        let store = InterfaceLocalesStore(client: client)
        var committed = "de"
        let task = Task { @MainActor in
            try await store.savePreference("ar") { committed = $0 }
        }
        await client.waitForRequest()
        await client.finish(error: .refused)
        do {
            _ = try await task.value
            XCTFail("a server refusal must fail the selection")
        } catch LanguageSelectionClient.Failure.refused {}
        XCTAssertEqual(committed, "de")
        XCTAssertFalse(store.isSaving)
        let retry = Task { @MainActor in
            try await store.savePreference("ar") { committed = $0 }
        }
        await client.waitForRequest()
        await client.finish()
        _ = try await retry.value
        XCTAssertEqual(committed, "ar")
        XCTAssertEqual(TextDirection.layoutDirection(of: committed), .rightToLeft)
    }

    func testCancellationDoesNotCommitEvenWhenTheTransportEventuallySucceeds() async throws {
        let client = LanguageSelectionClient()
        let store = InterfaceLocalesStore(client: client)
        var committed: String?
        let task = Task { @MainActor in
            try await store.savePreference("ar") { committed = $0 }
        }
        await client.waitForRequest()
        task.cancel()
        await client.finish()
        do {
            _ = try await task.value
            XCTFail("a cancelled picker must not commit its language")
        } catch is CancellationError {}
        XCTAssertNil(committed)
        XCTAssertFalse(store.isSaving)
    }

    func testASecondWriteCannotRaceTheFirstSelection() async throws {
        let client = LanguageSelectionClient()
        let store = InterfaceLocalesStore(client: client)
        var committed: String?
        let first = Task { @MainActor in
            try await store.savePreference("ar") { committed = $0 }
        }
        await client.waitForRequest()
        do {
            try await store.savePreference("de") { committed = $0 }
            XCTFail("only one language write may be in flight")
        } catch InterfaceLocaleSelectionError.alreadySaving {}
        await client.finish()
        _ = try await first.value
        let requested = await client.requested
        XCTAssertEqual(requested, ["ar"])
        XCTAssertEqual(committed, "ar")
    }

    func testTheCatalogueIsPublicAndTheLanguageWriteUsesTheSettingsContract() async throws {
        KitHTTPStub.reset { request in
            if request.path == "/i18n/locales" {
                return .json(200, KitHTTPStub.envelope(#"{"default_locale":"en","locales":[{"code":"en","name":"English","native_name":"English"},{"code":"ar","name":"Arabic","native_name":"العربية"}]}"#))
            }
            return .json(200, KitHTTPStub.envelope("{}"))
        }
        defer { KitHTTPStub.reset { _ in .json(404, KitHTTPStub.notFoundBody) } }
        let client = InterfaceLocalesClient(apiClient: try KitHTTPStub.client(), queryClient: nil)
        let catalogue = try await client.list()
        XCTAssertEqual(catalogue.locales.map(\.code), ["en", "ar"])
        XCTAssertNil(KitHTTPStub.requests("GET", "/i18n/locales").first?.bearer)
        try await client.updateLocale("ar")
        let write = KitHTTPStub.requests("PUT", "/users/me/locale").first
        XCTAssertEqual(write?.json["app_locale"] as? String, "ar")
        XCTAssertEqual(write?.bearer, "token")
        XCTAssertEqual(catalogue.serverLocale(for: AppLanguagePreference.system, deviceLanguage: "ar-SA"), "ar")
    }
}

private actor LanguageSelectionClient: InterfaceLocalesClientProtocol {
    enum Failure: Error { case refused }
    private(set) var requested: [String] = []
    private var pending: CheckedContinuation<Void, Error>?
    private var requestWaiter: CheckedContinuation<Void, Never>?

    func list() async throws -> InterfaceLocales {
        InterfaceLocales(defaultLocale: "en", locales: [
            InterfaceLocale(code: "en", name: "English", nativeName: "English"),
            InterfaceLocale(code: "ar", name: "Arabic", nativeName: "العربية"),
        ])
    }

    func updateLocale(_ code: String) async throws {
        requested.append(code)
        try await withCheckedThrowingContinuation { continuation in
            pending = continuation
            requestWaiter?.resume()
            requestWaiter = nil
        }
    }

    func waitForRequest() async {
        guard pending == nil else { return }
        await withCheckedContinuation { requestWaiter = $0 }
    }

    func finish(error: Failure? = nil) {
        let continuation = pending
        pending = nil
        if let error { continuation?.resume(throwing: error) }
        else { continuation?.resume() }
    }
}
