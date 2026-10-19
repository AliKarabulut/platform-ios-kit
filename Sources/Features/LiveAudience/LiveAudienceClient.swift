import Foundation

/// The platform's live audience (`live-audience`, plan 58 § 6): how many people are live in the
/// app, or in one area of it, now — the server's real count (1 is 1, never rounded), the same
/// number for every reader. A view shows `online` only when it is not `nil`; when nobody is live,
/// when the server's count is stale and for an area the app does not have there is no number, and
/// a view says something else instead (never "0 online").
nonisolated enum LiveAudienceArea: String, Equatable, Sendable {
    /// Every live socket of the app.
    case app
    /// The games area (the `games` capability).
    case games
}

nonisolated struct LiveAudience: Equatable, Sendable {
    let area: LiveAudienceArea
    /// The real count (at least 1); `nil` when there is no number to show.
    let online: Int?
    let asOf: Date?

    static func unknown(_ area: LiveAudienceArea) -> LiveAudience {
        LiveAudience(area: area, online: nil, asOf: nil)
    }
}

nonisolated protocol LiveAudienceClientProtocol: Sendable {
    func audience(_ area: LiveAudienceArea) async throws -> LiveAudience
}

nonisolated struct LiveAudienceClient: LiveAudienceClientProtocol {
    /// How often a screen that shows the figure may ask again: the server recomputes it once a minute.
    static let refreshInterval: Duration = .seconds(60)

    let apiClient: APIClient

    func audience(_ area: LiveAudienceArea) async throws -> LiveAudience {
        let dto: LiveAudienceDTO = try await apiClient.send(APIRequest(
            endpoint: APIEndpoint(path: "/live-audience", query: [APIQueryItem("area", area.rawValue)])
        ))
        return LiveAudience(
            area: LiveAudienceArea(rawValue: dto.area ?? "") ?? area,
            online: dto.online.flatMap { $0 >= 0 ? $0 : nil },
            asOf: dto.asOf.flatMap(ServerInstant.date(from:))
        )
    }
}

/// A host without a session or backend: there is never a number.
nonisolated struct UnavailableLiveAudienceClient: LiveAudienceClientProtocol {
    func audience(_ area: LiveAudienceArea) async throws -> LiveAudience { .unknown(area) }
}

private nonisolated struct LiveAudienceDTO: Decodable, Sendable {
    let area: String?
    let online: Int?
    let asOf: String?
}
