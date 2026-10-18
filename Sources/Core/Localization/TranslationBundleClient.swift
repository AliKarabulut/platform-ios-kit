import Foundation

nonisolated enum TranslationBundleFetchResult: Equatable, Sendable {
    case modified(TranslationBundle)
    case notModified
}

nonisolated enum TranslationBundleClientError: Error, Equatable, Sendable {
    case invalidURL
    case invalidResponse(statusCode: Int?)
    case transport(URLError.Code)
}

nonisolated enum TranslationNamespace {
    /// The app's own interface strings.
    static let app = "translation"
    /// The titles and bodies of inbox notifications (`notification.daily_goal.title`, …).
    static let notification = "notification"
}

/// Fetches one i18n namespace's bundle; one client per namespace.
nonisolated final class TranslationBundleClient: Sendable {
    let namespace: String
    private let origin: URL
    private let appID: String
    private let session: URLSession
    private let timeoutInterval: TimeInterval

    init(
        origin: URL,
        appID: String,
        namespace: String = TranslationNamespace.app,
        session: URLSession = .shared,
        timeoutInterval: TimeInterval = 10
    ) {
        self.namespace = namespace
        self.origin = origin
        self.appID = appID
        self.session = session
        self.timeoutInterval = timeoutInterval
    }

    /// The same deployment and app, another namespace.
    func namespaced(_ namespace: String) -> TranslationBundleClient {
        TranslationBundleClient(
            origin: origin,
            appID: appID,
            namespace: namespace,
            session: session,
            timeoutInterval: timeoutInterval
        )
    }

    func fetch(locale: String, etag: String?) async throws -> TranslationBundleFetchResult {
        let requestedLocale = InterfaceLanguage.normalized(locale)
        guard var components = URLComponents(
            url: origin.appendingPathComponent("api/v1/i18n/translations"),
            resolvingAgainstBaseURL: false
        ) else {
            throw TranslationBundleClientError.invalidURL
        }
        components.queryItems = [URLQueryItem(name: "locale", value: requestedLocale)]
        if namespace != TranslationNamespace.app {
            components.queryItems?.append(URLQueryItem(name: "namespace", value: namespace))
        }
        guard let url = components.url else {
            throw TranslationBundleClientError.invalidURL
        }

        var request = URLRequest(url: url)
        request.timeoutInterval = timeoutInterval
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(appID, forHTTPHeaderField: "X-App-ID")
        if let etag, !etag.isEmpty {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as URLError {
            throw TranslationBundleClientError.transport(error.code)
        } catch {
            throw TranslationBundleClientError.transport(.unknown)
        }

        guard let httpResponse = response as? HTTPURLResponse else {
            throw TranslationBundleClientError.invalidResponse(statusCode: nil)
        }
        if httpResponse.statusCode == 304 {
            return .notModified
        }
        guard (200 ... 299).contains(httpResponse.statusCode), !data.isEmpty else {
            throw TranslationBundleClientError.invalidResponse(statusCode: httpResponse.statusCode)
        }

        let envelope: TranslationEnvelope
        do {
            envelope = try APIJSON.makeDecoder().decode(TranslationEnvelope.self, from: data)
        } catch {
            throw TranslationBundleClientError.invalidResponse(statusCode: httpResponse.statusCode)
        }
        guard envelope.success else {
            throw TranslationBundleClientError.invalidResponse(statusCode: httpResponse.statusCode)
        }

        let responseETag = httpResponse.value(forHTTPHeaderField: "ETag") ?? envelope.data.etag
        return .modified(
            TranslationBundle(
                requestedLocale: requestedLocale,
                servedLocale: InterfaceLanguage.normalized(envelope.data.locale),
                etag: responseETag,
                translations: envelope.data.translations,
                storedAt: Date()
            )
        )
    }
}

private nonisolated struct TranslationEnvelope: Decodable, Sendable {
    let success: Bool
    let data: TranslationPayload
}

private nonisolated struct TranslationPayload: Decodable, Sendable {
    let locale: String
    let etag: String
    let translations: [String: TranslationValue]
}
