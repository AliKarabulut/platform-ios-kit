import Foundation

nonisolated enum LegalDocumentFetchResult: Equatable, Sendable {
    case modified(document: LegalDocument, etag: String)
    case notModified
    case unpublished
}

nonisolated enum LegalDocumentClientError: Error, Equatable, Sendable {
    case invalidResponse(statusCode: Int?)
    case transport(URLError.Code)
}

nonisolated final class LegalDocumentClient: Sendable {
    private let origin: URL
    private let appID: String
    private let session: URLSession
    private let timeoutInterval: TimeInterval

    init(
        origin: URL,
        appID: String,
        session: URLSession = .shared,
        timeoutInterval: TimeInterval = 10
    ) {
        self.origin = origin
        self.appID = appID
        self.session = session
        self.timeoutInterval = timeoutInterval
    }

    func fetch(
        kind: LegalDocumentKind,
        requestedLocale: String,
        etag: String?
    ) async throws -> LegalDocumentFetchResult {
        let url = origin
            .appendingPathComponent("api/v1/legal")
            .appendingPathComponent(kind.rawValue)
        var request = URLRequest(url: url)
        request.timeoutInterval = timeoutInterval
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(appID, forHTTPHeaderField: "X-App-ID")
        request.setValue(requestedLocale, forHTTPHeaderField: "Accept-Language")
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
            throw LegalDocumentClientError.transport(error.code)
        } catch {
            throw LegalDocumentClientError.transport(.unknown)
        }

        guard let response = response as? HTTPURLResponse else {
            throw LegalDocumentClientError.invalidResponse(statusCode: nil)
        }
        if response.statusCode == 304 { return .notModified }
        if response.statusCode == 404 { return .unpublished }
        guard (200 ... 299).contains(response.statusCode), !data.isEmpty else {
            throw LegalDocumentClientError.invalidResponse(statusCode: response.statusCode)
        }

        let envelope: LegalDocumentEnvelope
        do {
            envelope = try APIJSON.makeDecoder().decode(LegalDocumentEnvelope.self, from: data)
        } catch {
            throw LegalDocumentClientError.invalidResponse(statusCode: response.statusCode)
        }
        guard envelope.success, envelope.data.kind == kind else {
            throw LegalDocumentClientError.invalidResponse(statusCode: response.statusCode)
        }
        let responseETag = response.value(forHTTPHeaderField: "ETag") ?? ""
        return .modified(document: envelope.data, etag: responseETag)
    }
}

private nonisolated struct LegalDocumentEnvelope: Decodable, Sendable {
    let success: Bool
    let data: LegalDocument
}
