import Foundation
import Testing
@testable import AppHost

@Suite("Disk cache", .serialized)
struct DiskCacheTests {
    @Test("Pruning removes stale, partial, and least recently used over-budget files across kinds")
    func pruning() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let audio = try folder("audio", in: root)
        let images = try folder("images", in: root)
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let old = audio.appendingPathComponent("old.mp3")
        let partial = audio.appendingPathComponent("cut.mp3.part")
        let olderLarge = images.appendingPathComponent("large-a.webp")
        let newerLarge = audio.appendingPathComponent("large-b.mp3")
        try Data([1]).write(to: old)
        try Data([1]).write(to: partial)
        try Data(repeating: 1, count: 26 * 1_024 * 1_024).write(to: olderLarge)
        try Data(repeating: 2, count: 26 * 1_024 * 1_024).write(to: newerLarge)
        try setDate(now.addingTimeInterval(-31 * 86_400), of: old)
        try setDate(now.addingTimeInterval(-20), of: olderLarge)
        try setDate(now.addingTimeInterval(-10), of: newerLarge)
        let cache = DiskCache(directory: root, now: { now }, maximumBytes: 50 * 1_024 * 1_024)

        try await cache.prune()

        #expect(!FileManager.default.fileExists(atPath: old.path))
        #expect(!FileManager.default.fileExists(atPath: partial.path))
        #expect(!FileManager.default.fileExists(atPath: olderLarge.path))
        #expect(FileManager.default.fileExists(atPath: newerLarge.path))
    }

    @Test("Inserted data reads back under the SHA-256 URL name and marks the file used")
    func insertAndRead() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        let cache = DiskCache(directory: root, now: { now })
        let remote = try #require(URL(string: "https://cdn.example/covers/book-1a2b.webp"))

        #expect(await cache.data(for: remote, kind: .images) == nil)
        let file = try await cache.insert(Data("cover".utf8), for: remote, kind: .images)

        #expect(file == cache.location(for: remote, kind: .images))
        #expect(file.pathExtension == "webp")
        #expect(await cache.data(for: remote, kind: .images) == Data("cover".utf8))
        #expect(await cache.contains(remote, kind: .images))
        #expect(await !cache.contains(remote, kind: .audio))
    }

    @Test("Size counts every kind but not partial files, and clear removes all of them")
    func sizeAndClear() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let audio = try folder("audio", in: root)
        let images = try folder("images", in: root)
        try Data(repeating: 1, count: 1_024).write(to: audio.appendingPathComponent("voice.mp3"))
        try Data(repeating: 1, count: 512).write(to: audio.appendingPathComponent("voice.mp3.part"))
        try Data(repeating: 1, count: 2_048).write(to: images.appendingPathComponent("cover.webp"))
        let cache = DiskCache(directory: root)

        #expect(try await cache.sizeBytes() == 3_072)
        try await cache.clear()
        #expect(try await cache.sizeBytes() == 0)
        #expect(!FileManager.default.fileExists(atPath: root.path))
    }

    @Test("A clear rejects old image and audio writes, including an initially empty cache")
    func clearRejectsOldDownloads() async throws {
        let root = try temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let cache = DiskCache(directory: root)
        let remote = try #require(URL(string: "https://cdn.example/pending.webp"))
        let audio = try #require(URL(string: "https://cdn.example/pending.mp3"))
        let generation = await cache.currentGeneration()
        try await cache.clear()
        try await cache.clear()

        do {
            _ = try await cache.insert(Data([1]), for: remote, kind: .images, generation: generation)
            Issue.record("an old image download must not recreate the cleared cache")
        } catch is CancellationError {} catch { throw error }

        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try Data([2]).write(to: temporary)
        do {
            _ = try await cache.insertFile(at: temporary, for: audio, kind: .audio, generation: generation)
            Issue.record("an old audio download must not recreate the cleared cache")
        } catch is CancellationError {} catch { throw error }
        #expect(!FileManager.default.fileExists(atPath: temporary.path))
        #expect(try await cache.sizeBytes() == 0)

        let current = await cache.currentGeneration()
        try await cache.insert(Data([3]), for: remote, kind: .images, generation: current)
        #expect(await cache.data(for: remote, kind: .images) == Data([3]))
    }

    private func folder(_ name: String, in root: URL) throws -> URL {
        let url = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func setDate(_ date: Date, of url: URL) throws {
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }

    private func temporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("DiskCacheTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
