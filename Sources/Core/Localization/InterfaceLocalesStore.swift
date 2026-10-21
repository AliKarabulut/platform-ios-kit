import Combine
import Foundation

nonisolated enum InterfaceLocaleSelectionError: Error, Equatable, Sendable {
    case unavailable
    case alreadySaving
}

/// The offered interface languages and the backend-first selection transaction. Selecting
/// "system" persists that device choice, while the backend receives an offered base language.
@MainActor
final class InterfaceLocalesStore: ObservableObject {
    @Published private(set) var catalogue: InterfaceLocales = .fallback
    @Published private(set) var isSaving = false
    @Published private(set) var catalogueFailed = false
    private var client: (any InterfaceLocalesClientProtocol)?

    init(client: (any InterfaceLocalesClientProtocol)? = nil) {
        self.client = client
    }

    func load(client: any InterfaceLocalesClientProtocol) async {
        self.client = client
        do {
            let next = try await client.list()
            try Task.checkCancellation()
            catalogue = next
            catalogueFailed = false
        } catch is CancellationError {
            return
        } catch {
            catalogueFailed = true
        }
    }

    /// The UI language, layout direction and saved choice stay unchanged while the request is
    /// pending or fails. A cancellation never commits a device preference. Parallel writes are
    /// refused so a slower response cannot replace a newer selection.
    @discardableResult
    func savePreference(
        _ choice: String,
        deviceLanguage: String = DeviceLanguage.identifier,
        commit: @MainActor (String) -> Void = AppLanguagePreference.store
    ) async throws -> String {
        guard !isSaving else { throw InterfaceLocaleSelectionError.alreadySaving }
        guard let client else { throw InterfaceLocaleSelectionError.unavailable }
        isSaving = true
        defer { isSaving = false }
        let serverCode = catalogue.serverLocale(for: choice, deviceLanguage: deviceLanguage)
        try await client.updateLocale(serverCode)
        try Task.checkCancellation()
        commit(choice)
        return serverCode
    }
}

extension InterfaceLocales {
    /// Only the device-language choice falls back to the offered default, matching onboarding
    /// and the language picker. Explicit choices are still validated by the backend.
    func serverLocale(for choice: String, deviceLanguage: String) -> String {
        guard choice == AppLanguagePreference.system else { return InterfaceLanguage.normalized(choice) }
        let deviceCode = InterfaceLanguage.normalized(deviceLanguage)
        return locales.contains { $0.code == deviceCode } ? deviceCode : defaultLocale
    }
}
