import CryptoKit
import Foundation

actor NarrationAudioCache {
    typealias Now = @Sendable () -> Date

    private static let folderName = "narration-audio"
    private static let maximumAge: TimeInterval = 30 * 24 * 60 * 60
    private static let maximumBytes: Int64 = 50 * 1_024 * 1_024

    private let directory: URL
    private let session: URLSession
    private let fileManager: FileManager
    private let now: Now
    private var prefetching: Set<String> = []

    init(
        cachesDirectory: URL? = nil,
        session: URLSession = .shared,
        fileManager: FileManager = .default,
        now: @escaping Now = Date.init
    ) throws {
        let baseDirectory: URL
        if let cachesDirectory {
            baseDirectory = cachesDirectory
        } else {
            baseDirectory = try fileManager.url(
                for: .cachesDirectory,
                in: .userDomainMask,
                appropriateFor: nil,
                create: true
            )
        }
        directory = baseDirectory.appendingPathComponent(Self.folderName, isDirectory: true)
        self.session = session
        self.fileManager = fileManager
        self.now = now
    }

    func resolve(_ remoteURL: URL) async throws -> URL {
        try Task.checkCancellation()
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent(Self.fileName(for: remoteURL))

        if validFileExists(at: destination) {
            try? fileManager.setAttributes([.modificationDate: now()], ofItemAtPath: destination.path)
            try prune(excluding: destination)
            return destination
        }

        let partial = directory.appendingPathComponent("\(destination.lastPathComponent).part")
        try? fileManager.removeItem(at: partial)
        do {
            let (temporary, response) = try await session.download(from: remoteURL)
            try Task.checkCancellation()
            guard let response = response as? HTTPURLResponse,
                  (200 ... 299).contains(response.statusCode)
            else {
                throw URLError(.badServerResponse)
            }
            try fileManager.moveItem(at: temporary, to: partial)
            try Task.checkCancellation()
            if fileManager.fileExists(atPath: destination.path) {
                _ = try fileManager.replaceItemAt(destination, withItemAt: partial)
            } else {
                try fileManager.moveItem(at: partial, to: destination)
            }
            try fileManager.setAttributes([.modificationDate: now()], ofItemAtPath: destination.path)
            try prune(excluding: destination)
            return destination
        } catch {
            try? fileManager.removeItem(at: partial)
            throw error
        }
    }

    func playableURL(for remoteURL: URL) -> URL {
        let name = Self.fileName(for: remoteURL)
        guard !prefetching.contains(name) else { return remoteURL }
        let destination = directory.appendingPathComponent(name)
        return validFileExists(at: destination) ? destination : remoteURL
    }

    func prefetch(_ remoteURL: URL) {
        let name = Self.fileName(for: remoteURL)
        guard !prefetching.contains(name),
              !validFileExists(at: directory.appendingPathComponent(name))
        else { return }
        prefetching.insert(name)
        Task {
            _ = try? await self.resolve(remoteURL)
            self.finishPrefetch(name)
        }
    }

    private func finishPrefetch(_ name: String) {
        prefetching.remove(name)
    }

    func prune() throws {
        try prune(excluding: nil)
    }

    func sizeBytes() throws -> Int64 {
        guard fileManager.fileExists(atPath: directory.path) else { return 0 }
        let keys: Set<URLResourceKey> = [.fileSizeKey, .isRegularFileKey]
        return try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ).reduce(into: 0) { total, url in
            let values = try url.resourceValues(forKeys: keys)
            guard values.isRegularFile == true, url.pathExtension != "part" else { return }
            total += Int64(values.fileSize ?? 0)
        }
    }

    func clear() throws {
        guard fileManager.fileExists(atPath: directory.path) else { return }
        try fileManager.removeItem(at: directory)
    }

    private func validFileExists(at url: URL) -> Bool {
        guard let attributes = try? fileManager.attributesOfItem(atPath: url.path),
              let size = attributes[.size] as? NSNumber
        else {
            return false
        }
        return size.int64Value > 0
    }

    private func prune(excluding protectedURL: URL?) throws {
        guard fileManager.fileExists(atPath: directory.path) else { return }
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        let cutoff = now().addingTimeInterval(-Self.maximumAge)
        var entries: [(url: URL, date: Date, size: Int64)] = []

        for url in try fileManager.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) {
            if url == protectedURL { continue }
            let values = try url.resourceValues(forKeys: keys)
            guard values.isRegularFile == true else { continue }
            let date = values.contentModificationDate ?? .distantPast
            let size = Int64(values.fileSize ?? 0)
            if url.pathExtension == "part" || date < cutoff || size <= 0 {
                try fileManager.removeItem(at: url)
            } else {
                entries.append((url, date, size))
            }
        }

        var totalBytes = entries.reduce(Int64(0)) { $0 + $1.size }
        if let protectedURL,
           let attributes = try? fileManager.attributesOfItem(atPath: protectedURL.path),
           let size = attributes[.size] as? NSNumber
        {
            totalBytes += size.int64Value
        }
        for entry in entries.sorted(by: { $0.date < $1.date }) where totalBytes > Self.maximumBytes {
            try fileManager.removeItem(at: entry.url)
            totalBytes -= entry.size
        }
    }

    private static func fileName(for remoteURL: URL) -> String {
        let digest = SHA256.hash(data: Data(remoteURL.absoluteString.utf8))
        let hash = digest.map { String(format: "%02x", $0) }.joined()
        let remoteExtension = remoteURL.pathExtension.lowercased()
        let safeExtension = remoteExtension.range(of: #"^[a-z0-9]{1,8}$"#, options: .regularExpression) == nil
            ? "mp3"
            : remoteExtension
        return "\(hash).\(safeExtension)"
    }
}
