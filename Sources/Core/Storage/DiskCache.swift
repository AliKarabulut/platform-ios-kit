import CryptoKit
import Foundation

/// The app's one on-device cache for downloaded files. Each kind (narration audio, remote images,
/// …) keeps its own folder under `Caches/DiskCache`, but they share one size budget, one pruning
/// pass and one clear, so Settings shows and empties all of it at once. A file is named by the
/// SHA-256 of its remote URL; reading it marks it used, and pruning drops what has not been used
/// for `maximumAge`, then the least recently used until the folder fits `maximumBytes`.
actor DiskCache {
    typealias Now = @Sendable () -> Date

    nonisolated enum Kind: String, CaseIterable, Sendable {
        case audio
        case images

        fileprivate var fallbackExtension: String {
            switch self {
            case .audio: "mp3"
            case .images: "img"
            }
        }
    }

    static let shared = DiskCache()

    static let defaultMaximumBytes: Int64 = 300 * 1_024 * 1_024
    static let maximumAge: TimeInterval = 30 * 24 * 60 * 60
    /// Inserting prunes again only after this much new data, so a burst of covers does not list
    /// the folder once per image.
    private static let pruneEveryBytes: Int64 = 16 * 1_024 * 1_024

    nonisolated let directory: URL
    private let fileManager: FileManager
    private let now: Now
    private let maximumBytes: Int64
    private var bytesSincePrune: Int64?
    private var writeGeneration = UUID()

    init(
        directory: URL? = nil,
        fileManager: FileManager = .default,
        now: @escaping Now = Date.init,
        maximumBytes: Int64 = DiskCache.defaultMaximumBytes
    ) {
        self.directory = directory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DiskCache", isDirectory: true)
        self.fileManager = fileManager
        self.now = now
        self.maximumBytes = maximumBytes
    }

    /// Where the file for `remoteURL` lives, whether or not it has been downloaded yet.
    nonisolated func location(for remoteURL: URL, kind: Kind) -> URL {
        directory
            .appendingPathComponent(kind.rawValue, isDirectory: true)
            .appendingPathComponent(Self.fileName(for: remoteURL, kind: kind))
    }

    func contains(_ remoteURL: URL, kind: Kind) -> Bool {
        isValidFile(location(for: remoteURL, kind: kind))
    }

    /// The cached file, marked as just used, or nil when it has not been downloaded.
    func file(for remoteURL: URL, kind: Kind) -> URL? {
        let file = location(for: remoteURL, kind: kind)
        guard isValidFile(file) else { return nil }
        try? fileManager.setAttributes([.modificationDate: now()], ofItemAtPath: file.path)
        return file
    }

    func data(for remoteURL: URL, kind: Kind) -> Data? {
        file(for: remoteURL, kind: kind).flatMap { try? Data(contentsOf: $0) }
    }

    /// A download captures this before starting; clear invalidates every older writer.
    func currentGeneration() -> UUID { writeGeneration }

    @discardableResult
    func insert(_ data: Data, for remoteURL: URL, kind: Kind, generation: UUID? = nil) throws -> URL {
        try Task.checkCancellation()
        if let generation, generation != writeGeneration { throw CancellationError() }
        let destination = location(for: remoteURL, kind: kind)
        try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: destination, options: .atomic)
        return try finishInsert(destination, bytes: Int64(data.count))
    }

    /// Moves a finished download into the cache; a half-moved file never takes the final name.
    @discardableResult
    func insertFile(at temporary: URL, for remoteURL: URL, kind: Kind, generation: UUID? = nil) throws -> URL {
        guard !Task.isCancelled, generation == nil || generation == writeGeneration else {
            try? fileManager.removeItem(at: temporary)
            throw CancellationError()
        }
        let destination = location(for: remoteURL, kind: kind)
        let partial = destination.appendingPathExtension("part")
        try fileManager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fileManager.removeItem(at: partial)
        do {
            try fileManager.moveItem(at: temporary, to: partial)
            if fileManager.fileExists(atPath: destination.path) {
                _ = try fileManager.replaceItemAt(destination, withItemAt: partial)
            } else {
                try fileManager.moveItem(at: partial, to: destination)
            }
        } catch {
            try? fileManager.removeItem(at: partial)
            throw error
        }
        return try finishInsert(destination, bytes: fileSize(destination))
    }

    /// Drops one file (a damaged download), so the next read downloads it again.
    func remove(_ remoteURL: URL, kind: Kind) {
        try? fileManager.removeItem(at: location(for: remoteURL, kind: kind))
    }

    func sizeBytes() throws -> Int64 {
        try entries().reduce(0) { $0 + $1.size }
    }

    func clear() throws {
        writeGeneration = UUID()
        bytesSincePrune = nil
        guard fileManager.fileExists(atPath: directory.path) else { return }
        try fileManager.removeItem(at: directory)
    }

    func prune() throws {
        try prune(excluding: nil)
    }

    private func finishInsert(_ destination: URL, bytes: Int64) throws -> URL {
        try fileManager.setAttributes([.modificationDate: now()], ofItemAtPath: destination.path)
        let pending = (bytesSincePrune ?? Self.pruneEveryBytes) + bytes
        if pending >= Self.pruneEveryBytes {
            try prune(excluding: destination)
        } else {
            bytesSincePrune = pending
        }
        return destination
    }

    private func prune(excluding protectedURL: URL?) throws {
        let cutoff = now().addingTimeInterval(-Self.maximumAge)
        var kept: [(url: URL, date: Date, size: Int64)] = []
        var totalBytes: Int64 = 0
        for entry in try entries(includingPartial: true) {
            if entry.url == protectedURL {
                totalBytes += entry.size
            } else if entry.url.pathExtension == "part" || entry.date < cutoff || entry.size <= 0 {
                try fileManager.removeItem(at: entry.url)
            } else {
                kept.append(entry)
                totalBytes += entry.size
            }
        }
        for entry in kept.sorted(by: { $0.date < $1.date }) where totalBytes > maximumBytes {
            try fileManager.removeItem(at: entry.url)
            totalBytes -= entry.size
        }
        bytesSincePrune = 0
    }

    /// Every file of every kind; partial downloads only when asked, since they are not cache yet.
    private func entries(includingPartial: Bool = false) throws -> [(url: URL, date: Date, size: Int64)] {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        var result: [(url: URL, date: Date, size: Int64)] = []
        for kind in Kind.allCases {
            let folder = directory.appendingPathComponent(kind.rawValue, isDirectory: true)
            guard fileManager.fileExists(atPath: folder.path) else { continue }
            for url in try fileManager.contentsOfDirectory(
                at: folder,
                includingPropertiesForKeys: Array(keys),
                options: [.skipsHiddenFiles]
            ) {
                let values = try url.resourceValues(forKeys: keys)
                guard values.isRegularFile == true, includingPartial || url.pathExtension != "part" else { continue }
                result.append((url, values.contentModificationDate ?? .distantPast, Int64(values.fileSize ?? 0)))
            }
        }
        return result
    }

    private func isValidFile(_ url: URL) -> Bool {
        fileSize(url) > 0
    }

    private func fileSize(_ url: URL) -> Int64 {
        ((try? fileManager.attributesOfItem(atPath: url.path))?[.size] as? NSNumber)?.int64Value ?? 0
    }

    private nonisolated static func fileName(for remoteURL: URL, kind: Kind) -> String {
        let digest = SHA256.hash(data: Data(remoteURL.absoluteString.utf8))
        let hash = digest.map { String(format: "%02x", $0) }.joined()
        let remoteExtension = remoteURL.pathExtension.lowercased()
        let safeExtension = remoteExtension.range(of: #"^[a-z0-9]{1,8}$"#, options: .regularExpression) == nil
            ? kind.fallbackExtension
            : remoteExtension
        return "\(hash).\(safeExtension)"
    }
}
