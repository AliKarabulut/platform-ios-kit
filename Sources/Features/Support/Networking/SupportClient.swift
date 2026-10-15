import Foundation

nonisolated protocol SupportClientProtocol: Sendable {
    func faq(locale: String) async throws -> [SupportFAQItem]
    func createTicket(_ draft: SupportTicketDraft) async throws -> SupportTicketReceipt
    func requests(cursor: String?) async throws -> SupportRequestPage
    func requestBox() async throws -> RequestBoxState
    func markRequestBoxOpened() async throws -> RequestBoxState
    func reportReasons(for type: ReportTargetType) async throws -> ReportReasons
    func createReport(_ request: CreateReportRequest) async throws -> CreateReportReceipt
    func versionStatus() async throws -> AppVersionStatus
}

extension SupportClientProtocol {
    func versionStatus() async throws -> AppVersionStatus { throw CancellationError() }
}

nonisolated final class SupportClient: SupportClientProtocol, Sendable {
    private let apiClient: APIClient

    init(apiClient: APIClient) { self.apiClient = apiClient }

    func faq(locale: String) async throws -> [SupportFAQItem] {
        let response: FAQDTO = try await apiClient.send(APIRequest(endpoint: APIEndpoint(
            path: "/support/faq", query: [APIQueryItem("locale", locale)]
        )))
        return response.items
    }

    func createTicket(_ draft: SupportTicketDraft) async throws -> SupportTicketReceipt {
        guard draft.isValid else { throw SupportValidationError.invalidTicket }
        return try await apiClient.send(try APIRequest(
            endpoint: APIEndpoint(.post, path: "/support/tickets"),
            body: TicketBody(draft: draft)
        ))
    }

    func requests(cursor: String?) async throws -> SupportRequestPage {
        var query = [APIQueryItem("limit", "20")]
        if let cursor { query.append(APIQueryItem("cursor", cursor)) }
        let response: RequestsDTO = try await apiClient.send(APIRequest(endpoint: APIEndpoint(
            path: "/support/requests", query: query
        )))
        return SupportRequestPage(
            items: response.items,
            nextCursor: response.pagination.nextCursor,
            hasMore: response.pagination.hasMore
        )
    }

    func requestBox() async throws -> RequestBoxState {
        try await apiClient.send(APIRequest(endpoint: APIEndpoint(path: "/support/request-box")))
    }

    func markRequestBoxOpened() async throws -> RequestBoxState {
        try await apiClient.send(APIRequest(endpoint: APIEndpoint(.post, path: "/support/request-box/opened")))
    }

    func reportReasons(for type: ReportTargetType) async throws -> ReportReasons {
        try await apiClient.send(APIRequest(endpoint: APIEndpoint(
            path: "/reports/reasons", query: [APIQueryItem("target_type", type.rawValue)]
        )))
    }

    func createReport(_ request: CreateReportRequest) async throws -> CreateReportReceipt {
        try await apiClient.send(try APIRequest(
            endpoint: APIEndpoint(.post, path: "/reports"), body: request
        ))
    }

    /// The server compares the version headers every request carries with its minimum; read
    /// `force_update` rather than recomputing it.
    func versionStatus() async throws -> AppVersionStatus {
        try await apiClient.send(APIRequest(endpoint: APIEndpoint(path: "/config"), authorization: .none))
    }
}

nonisolated private struct FAQDTO: Decodable, Sendable { let items: [SupportFAQItem] }
nonisolated private struct PaginationDTO: Decodable, Sendable {
    let nextCursor: String?
    let hasMore: Bool
}
nonisolated private struct RequestsDTO: Decodable, Sendable {
    let items: [SupportRequestItem]
    let pagination: PaginationDTO
}
nonisolated private struct TicketBody: Encodable, Sendable {
    struct Diagnostics: Encodable, Sendable { let surface: String }

    let topic: SupportTopic
    let requestKind: SupportRequestKind?
    let message: String
    let appVersion: String
    let platform = "ios"
    let diagnostics: Diagnostics?

    init(draft: SupportTicketDraft) {
        topic = draft.topic
        requestKind = draft.requestKind
        message = draft.normalizedMessage
        appVersion = draft.appVersion
        diagnostics = draft.diagnosticsSurface.map(Diagnostics.init(surface:))
    }
}
