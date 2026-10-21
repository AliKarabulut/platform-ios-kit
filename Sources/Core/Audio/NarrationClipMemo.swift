import CryptoKit
import Foundation

/// Remembers which narration clip a text was answered with, so playing it again (also offline)
/// goes straight to the audio file in `DiskCache` instead of asking `/narration/synthesize` again.
///
/// A text is charged once per user and app and free after, so skipping the repeat request changes
/// nothing on the server. The key is scoped to the signed-in user and the narration voice: another
/// account on the same device never reuses a clip it has not been delivered (it would skip the
/// charge), and a voice change asks for the new voice. An entry answers only while its audio file
/// is in the disk cache; pruned or cleared audio makes it a miss, so the request runs again.
///
/// Kept as one small JSON file inside the disk cache's folder (cleared with it), keys hashed so no
/// text or user id is written in the clear; at most `maximumEntries`, each for `DiskCache.maximumAge`.
actor NarrationClipMemo {
    static let shared = NarrationClipMemo()

    static let maximumEntries = 4_000

    /// Who is listening, in which voice: read when a play starts.
    nonisolated struct Context: Hashable, Sendable {
        /// The signed-in user's id.
        let scope: String
        /// The narration voice preference (`female`, `male`, …).
        let voice: String
    }

    nonisolated struct Key: Hashable, Sendable {
        let context: Context
        let language: String
        let text: String
        var readingID: String?
        var page: Int?

        fileprivate var digest: String {
            let parts = [context.scope, context.voice, language, readingID ?? "", page.map(String.init) ?? "", text]
            return SHA256.hash(data: Data(parts.joined(separator: "\u{1F}").utf8))
                .map { String(format: "%02x", $0) }.joined()
        }
    }

    private nonisolated struct Entry: Codable, Sendable {
        let audioURL: URL
        let startMS: Int?
        let endMS: Int?
        var usedAt: Date
    }

    private let diskCache: DiskCache
    private let file: URL
    private let now: @Sendable () -> Date
    private var entries: [String: Entry]?
    private var saveTask: Task<Void, Never>?
    private var generation = 0

    init(diskCache: DiskCache = .shared, now: @escaping @Sendable () -> Date = Date.init) {
        self.diskCache = diskCache
        self.file = diskCache.directory.appendingPathComponent("narration-clips.json")
        self.now = now
    }

    /// The remembered clip, only while its audio is on disk.
    func clip(for key: Key) async -> NarrationClip? {
        let generation = generation
        let digest = key.digest
        guard var entry = loaded()[digest] else { return nil }
        guard now().timeIntervalSince(entry.usedAt) < DiskCache.maximumAge,
              await diskCache.contains(entry.audioURL, kind: .audio)
        else {
            guard generation == self.generation else { return nil }
            entries?[digest] = nil
            scheduleSave()
            return nil
        }
        guard generation == self.generation else { return nil }
        entry.usedAt = now()
        entries?[digest] = entry
        scheduleSave()
        return NarrationClip(audioURL: entry.audioURL, startMS: entry.startMS, endMS: entry.endMS)
    }

    /// The audio URL remembered for `key`, whether or not it is on disk (for a prefetch).
    func audioURL(for key: Key) -> URL? {
        loaded()[key.digest]?.audioURL
    }

    func remember(_ clip: NarrationClip, for key: Key) {
        var all = loaded()
        all[key.digest] = Entry(audioURL: clip.audioURL, startMS: clip.startMS, endMS: clip.endMS, usedAt: now())
        if all.count > Self.maximumEntries {
            let drop = all.sorted { $0.value.usedAt < $1.value.usedAt }.prefix(all.count - Self.maximumEntries * 9 / 10)
            for (digest, _) in drop { all[digest] = nil }
        }
        entries = all
        scheduleSave()
    }

    func clear() {
        generation += 1
        saveTask?.cancel()
        saveTask = nil
        entries = [:]
        try? FileManager.default.removeItem(at: file)
    }

    private func loaded() -> [String: Entry] {
        if let entries { return entries }
        let read = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
        entries = read
        return read
    }

    /// Writes at most once a second; a burst of plays is one write.
    private func scheduleSave() {
        guard saveTask == nil else { return }
        saveTask = Task {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self.save()
        }
    }

    private func save() {
        saveTask = nil
        guard let entries, let data = try? JSONEncoder().encode(entries) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
