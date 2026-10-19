import SwiftUI

/// Warms images a screen is about to show — the next rows of a list, the next card of a round, the
/// next picture of a game — so they appear without a placeholder. Pass the frame the image will be
/// drawn in (points, as `RemoteImage` will see it): the same bitmap is decoded and kept in memory,
/// and the bytes land in the disk cache for offline use. Already-cached URLs cost nothing, nils
/// are skipped, and prefetches run a few at a time at utility priority.
@MainActor
enum ImagePrefetcher {
    static func prefetch(
        urls: [URL?],
        targetSize: CGSize,
        contentMode: ContentMode = .fill,
        loader: RemoteImageLoader = .shared
    ) {
        let request = RemoteImageRequest(pointSize: targetSize, scale: AppWindow.scale, contentMode: contentMode)
        loader.prefetch(unique(urls), request: request)
    }

    /// Downloads into the disk cache only, for images whose frame is not known yet.
    static func prefetchData(urls: [URL?], loader: RemoteImageLoader = .shared) {
        loader.prefetchData(unique(urls))
    }

    /// The items after `index` (up to `ahead`) of a list, for a row's `onAppear`.
    static func upcoming<Item>(_ items: [Item], after index: Int, ahead: Int = 8, url: (Item) -> URL?) -> [URL?] {
        guard index + 1 < items.count, ahead > 0 else { return [] }
        return items[(index + 1)..<min(items.count, index + 1 + ahead)].map(url)
    }

    private static func unique(_ urls: [URL?]) -> [URL] {
        var seen = Set<URL>()
        return urls.compactMap { $0 }.filter { seen.insert($0).inserted }
    }
}
