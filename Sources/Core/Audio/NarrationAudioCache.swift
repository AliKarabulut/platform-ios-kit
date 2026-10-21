import Foundation

/// Downloads narration audio into the shared `DiskCache` and answers with a local file to play.
actor NarrationAudioCache {
    private let diskCache: DiskCache
    private let session: URLSession
    private var prefetching: Set<URL> = []

    init(diskCache: DiskCache = .shared, session: URLSession = .shared) {
        self.diskCache = diskCache
        self.session = session
    }

    func resolve(_ remoteURL: URL) async throws -> URL {
        try Task.checkCancellation()
        let generation = await diskCache.currentGeneration()
        if let cached = await diskCache.file(for: remoteURL, kind: .audio) {
            return cached
        }
        let (temporary, response) = try await session.download(from: remoteURL)
        guard !Task.isCancelled else {
            try? FileManager.default.removeItem(at: temporary)
            throw CancellationError()
        }
        guard let response = response as? HTTPURLResponse,
              (200 ... 299).contains(response.statusCode)
        else {
            try? FileManager.default.removeItem(at: temporary)
            throw URLError(.badServerResponse)
        }
        return try await diskCache.insertFile(at: temporary, for: remoteURL, kind: .audio, generation: generation)
    }

    func playableURL(for remoteURL: URL) async -> URL {
        guard !prefetching.contains(remoteURL) else { return remoteURL }
        return await diskCache.contains(remoteURL, kind: .audio)
            ? diskCache.location(for: remoteURL, kind: .audio)
            : remoteURL
    }

    func prefetch(_ remoteURL: URL) async {
        guard !prefetching.contains(remoteURL),
              await !diskCache.contains(remoteURL, kind: .audio),
              !prefetching.contains(remoteURL)
        else { return }
        prefetching.insert(remoteURL)
        Task {
            _ = try? await self.resolve(remoteURL)
            self.finishPrefetch(remoteURL)
        }
    }

    private func finishPrefetch(_ remoteURL: URL) {
        prefetching.remove(remoteURL)
    }
}
