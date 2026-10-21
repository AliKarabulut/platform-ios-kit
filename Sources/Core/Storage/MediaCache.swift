import Foundation

/// The one clear and size of everything the kit keeps of downloaded media: the shared `DiskCache`
/// (audio, image bytes), the decoded images in memory and the narration clip memo. A Settings
/// "clear cache" row and a Debug reset call `clear()`; nothing clears one of them alone.
@MainActor
enum MediaCache {
    static func sizeBytes(diskCache: DiskCache = .shared) async throws -> Int64 {
        try await diskCache.sizeBytes()
    }

    static func clear(
        diskCache: DiskCache = .shared,
        images: RemoteImageLoader = .shared,
        clips: NarrationClipMemo = .shared
    ) async throws {
        images.cancelPendingAndClearMemory()
        await clips.clear()
        try await diskCache.clear()
    }
}
