import SwiftUI
import UIKit

struct RemoteImage: View {
    let url: URL?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            AppColor.fillSecondary
            if let url {
                asyncImage(url)
            }
        }
    }

    private func asyncImage(_ url: URL) -> some View {
        RemoteImageContent(url: url, reduceMotion: reduceMotion)
            .id(url)
    }
}

/// Retries a failed image when the connection comes back and every time the view reappears, so a
/// cover that failed once (or was cancelled mid-scroll) never stays empty.
private struct RemoteImageContent: View {
    let url: URL
    let reduceMotion: Bool

    @ObservedObject private var network = NetworkMonitor.shared
    @State private var image: UIImage?
    @State private var failed = false
    @State private var attempt = 0

    init(url: URL, reduceMotion: Bool) {
        self.url = url
        self.reduceMotion = reduceMotion
        _image = State(initialValue: RemoteImageLoader.shared.cached(url))
    }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .transition(.opacity)
            } else if !failed, !reduceMotion {
                RemoteImageShimmer()
            }
        }
        .task(id: attempt) { await load() }
        .onChange(of: network.isOffline) { offline in
            if !offline, failed { attempt += 1 }
        }
    }

    private func load() async {
        guard image == nil else { return }
        failed = false
        do {
            let loaded = try await RemoteImageLoader.shared.image(for: url)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.15)) { image = loaded }
        } catch {
            guard !Task.isCancelled else { return }
            failed = true
        }
    }
}

private struct RemoteImageShimmer: View {
    @State private var sweeps = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            LinearGradient(
                colors: [.clear, Color.white.opacity(colorScheme == .dark ? 0.1 : 0.5), .clear],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: proxy.size.width)
            .offset(x: sweeps ? proxy.size.width : -proxy.size.width)
            .task(id: proxy.size.width) {
                guard proxy.size.width > 0 else { return }
                sweeps = false
                withAnimation(.easeInOut(duration: 1.5).repeatForever(autoreverses: false)) {
                    sweeps = true
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Loads remote images for `RemoteImage`: decoded images stay in memory, the downloaded bytes stay
/// in the shared `DiskCache` across launches (image URLs carry a content hash, so a file never goes
/// stale), one request serves every view asking for the same URL, and a transient failure is
/// retried with backoff instead of leaving the view empty for good.
@MainActor
final class RemoteImageLoader {
    static let shared = RemoteImageLoader()

    private static let retryDelays: [Duration] = [.milliseconds(500), .seconds(2), .seconds(5)]

    private let memory = NSCache<NSURL, UIImage>()
    private var inFlight: [URL: Task<UIImage, Error>] = [:]
    private let session: URLSession

    private init() {
        memory.countLimit = 300
        let configuration = URLSessionConfiguration.default
        // DiskCache is the persistent cache; URLCache never kept these on disk
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 20
        configuration.waitsForConnectivity = false
        session = URLSession(configuration: configuration)
    }

    func cached(_ url: URL) -> UIImage? {
        memory.object(forKey: url as NSURL)
    }

    /// Drops the decoded images, for when the disk cache is cleared.
    func clearMemory() {
        memory.removeAllObjects()
    }

    /// An error means every attempt failed. The request is shared, so a view that leaves the screen
    /// does not cancel it: the image still lands in the cache for the next appearance.
    func image(for url: URL) async throws -> UIImage {
        if let cached = cached(url) { return cached }
        return try await (inFlight[url] ?? start(url)).value
    }

    private func start(_ url: URL) -> Task<UIImage, Error> {
        let session = session
        let task = Task<UIImage, Error> { [weak self] in
            defer { self?.inFlight[url] = nil }
            // detached so the decode stays off the main actor
            if let image = await Task.detached(priority: .userInitiated, operation: { await Self.readDisk(url) }).value {
                self?.memory.setObject(image, forKey: url as NSURL)
                return image
            }
            var attempt = 0
            while true {
                do {
                    let image = try await Self.fetch(url, session: session)
                    self?.memory.setObject(image, forKey: url as NSURL)
                    return image
                } catch {
                    guard Self.isTransient(error), attempt < Self.retryDelays.count else { throw error }
                    try await Task.sleep(for: Self.retryDelays[attempt])
                    attempt += 1
                }
            }
        }
        inFlight[url] = task
        return task
    }

    private nonisolated static func fetch(_ url: URL, session: URLSession) async throws -> UIImage {
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw LoadError.status(http.statusCode)
        }
        guard let image = UIImage(data: data) else { throw LoadError.undecodable }
        Task.detached(priority: .utility) { _ = try? await DiskCache.shared.insert(data, for: url, kind: .images) }
        return await image.byPreparingForDisplay() ?? image
    }

    private nonisolated static func readDisk(_ url: URL) async -> UIImage? {
        guard let data = await DiskCache.shared.data(for: url, kind: .images), let image = UIImage(data: data) else {
            return nil
        }
        return await image.byPreparingForDisplay() ?? image
    }

    private nonisolated static func isTransient(_ error: Error) -> Bool {
        switch error {
        case LoadError.status(let code):
            return code == 408 || code == 429 || code >= 500
        case LoadError.undecodable:
            // a truncated body decodes to nothing; another attempt usually gets the whole image
            return true
        case let error as URLError:
            return ![.badURL, .unsupportedURL, .fileDoesNotExist, .noPermissionsToReadFile].contains(error.code)
        default:
            return false
        }
    }

    private enum LoadError: Error {
        case status(Int)
        case undecodable
    }
}
