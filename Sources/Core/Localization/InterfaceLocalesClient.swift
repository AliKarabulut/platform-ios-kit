import Foundation

nonisolated struct InterfaceLocale: Equatable, Identifiable, Sendable {
    let code: String
    let name: String
    let nativeName: String

    var id: String { code }
}

nonisolated struct InterfaceLocales: Equatable, Sendable {
    let defaultLocale: String
    let locales: [InterfaceLocale]

    static let fallback = InterfaceLocales(
        defaultLocale: "en",
        locales: [InterfaceLocale(code: "en", name: "English", nativeName: "English")]
    )

    /// The locale's own name, else its code upper-cased.
    func label(for code: String) -> String {
        locales.first { $0.code == code }?.nativeName ?? code.uppercased()
    }
}

/// `GET /i18n/locales` (public) and `PUT /users/me/locale`.
nonisolated protocol InterfaceLocalesClientProtocol: Sendable {
    func list() async throws -> InterfaceLocales
    func updateLocale(_ code: String) async throws
}

nonisolated struct InterfaceLocalesClient: InterfaceLocalesClientProtocol {
    nonisolated private struct LocaleDTO: Decodable, Sendable {
        let code: String?
        let name: String?
        let nativeName: String?
    }

    nonisolated private struct LocalesDTO: Decodable, Sendable {
        let defaultLocale: String?
        let locales: [LocaleDTO]?
    }

    nonisolated private struct LocaleBody: Encodable, Sendable { let appLocale: String }

    /// The answer's body is not read.
    nonisolated private struct Ignored: Decodable, Sendable {
        init(from decoder: Decoder) throws {}
    }

    static let queryKey: QueryKey = ["interface-locales"]

    let apiClient: APIClient
    let queryClient: QueryClient?

    func list() async throws -> InterfaceLocales {
        let apiClient = self.apiClient
        let fetch: @Sendable () async throws -> InterfaceLocales = {
            let dto: LocalesDTO = try await apiClient.send(
                APIRequest(endpoint: APIEndpoint(path: "/i18n/locales"), authorization: .none)
            )
            return Self.parse(dto)
        }
        guard let queryClient else { return try await fetch() }
        return try await queryClient.fetch(Query(
            key: Self.queryKey,
            policy: QueryPolicy(staleTime: 10 * 60, retryCount: 1),
            fetcher: fetch
        ))
    }

    func updateLocale(_ code: String) async throws {
        let _: Ignored = try await apiClient.send(try APIRequest(
            endpoint: APIEndpoint(.put, path: "/users/me/locale"),
            body: LocaleBody(appLocale: code)
        ))
    }

    /// Incomplete rows are skipped; nothing left uses the English fallback.
    private static func parse(_ dto: LocalesDTO) -> InterfaceLocales {
        let locales = (dto.locales ?? []).compactMap { item -> InterfaceLocale? in
            guard let code = item.code.flatMap(languageOf), let name = item.name,
                  let nativeName = item.nativeName else { return nil }
            return InterfaceLocale(code: code, name: name, nativeName: nativeName)
        }
        guard let first = locales.first else { return .fallback }
        return InterfaceLocales(
            defaultLocale: dto.defaultLocale.flatMap(languageOf) ?? first.code,
            locales: locales
        )
    }

    /// The base language of a tag, lower-cased.
    static func languageOf(_ tag: String) -> String? {
        let trimmed = tag.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return InterfaceLanguage.normalized(trimmed)
    }
}
