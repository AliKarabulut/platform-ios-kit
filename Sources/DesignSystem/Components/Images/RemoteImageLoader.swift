import ImageIO
import SwiftUI
import UIKit

/// What a view (or a prefetch) asks of `RemoteImageLoader`: a frame in points at a display scale.
/// The frame's longer side in pixels is rounded up to a bucket, so frames of nearly the same size
/// share one decoded bitmap and a small layout change never decodes again.
nonisolated struct RemoteImageRequest: Hashable, Sendable {
    /// Bucketed longest side in pixels; `original` decodes the full image.
    let bucket: Int
    /// `.fill` covers the frame, `.fit` shows the whole image inside it.
    let fills: Bool

    var contentMode: ContentMode { fills ? .fill : .fit }

    static let unmeasured = -1
    static let original = 0
    /// Above the largest bucket the image is decoded at its own size.
    static let buckets = [64, 128, 192, 256, 384, 512, 768, 1_024, 1_536, 2_048]

    init(pointSize: CGSize, scale: CGFloat, contentMode: ContentMode = .fill) {
        fills = contentMode == .fill
        let side = max(pointSize.width, pointSize.height) * max(scale, 1)
        guard side.isFinite, side > 0 else {
            bucket = Self.unmeasured
            return
        }
        bucket = Self.buckets.first { CGFloat($0) >= side.rounded(.up) } ?? Self.original
    }

    /// The full image, whatever its size.
    static func fullSize(contentMode: ContentMode = .fit) -> RemoteImageRequest {
        RemoteImageRequest(bucket: original, fills: contentMode == .fill)
    }

    private init(bucket: Int, fills: Bool) {
        self.bucket = bucket
        self.fills = fills
    }

    /// The longest side, in pixels, a bitmap of an image `imagePixels` big needs for this request:
    /// `.fill` covers a `bucket`-sided square, `.fit` fits inside it; never more than the image.
    func requiredLongestSide(imagePixels: CGSize) -> Int {
        let longest = max(imagePixels.width, imagePixels.height)
        let shortest = min(imagePixels.width, imagePixels.height)
        guard bucket > 0, longest > 0, shortest > 0 else { return Int(longest) }
        let factor = fills ? CGFloat(bucket) / shortest : CGFloat(bucket) / longest
        return Int(min(longest, (longest * factor).rounded(.up)))
    }
}

/// Loads remote images for `RemoteImage` and `ImagePrefetcher`.
///
/// - Disk: the downloaded bytes stay in the shared `DiskCache` (kind `.images`, 30 days, LRU in the
///   one 300 MB budget). Image URLs carry a content hash, so a file never goes stale.
/// - Memory: decoded bitmaps in an `NSCache` bounded by bytes, one per (URL, size bucket, mode);
///   a larger bitmap already in memory serves a smaller frame.
/// - Decoding and downsampling (ImageIO thumbnails, decoded immediately) run off the main actor.
/// - One download serves every view and prefetch asking for the same URL; a view that leaves the
///   screen does not cancel it, so the bytes still land in the cache for the next appearance; a
///   transient failure is retried with backoff.
@MainActor
final class RemoteImageLoader {
    static let shared = RemoteImageLoader()

    private static let retryDelays: [Duration] = [.milliseconds(500), .seconds(2), .seconds(5)]
    static let memoryByteLimit = 160 * 1_024 * 1_024
    /// Prefetches run a few at a time, below what views on screen ask for.
    static let maximumConcurrentPrefetches = 4

    private struct VariantKey: Hashable {
        let url: URL
        let request: RemoteImageRequest
    }

    private let memory = NSCache<NSString, UIImage>()
    /// What is (or was) in `memory` per URL, largest first, to find a bitmap without a size.
    private var variants: [URL: [(name: NSString, longest: Int)]] = [:]
    /// The image's own pixel size, once one variant has been decoded.
    private var pixelSizes: [URL: CGSize] = [:]
    private var downloads: [URL: Task<Data, Error>] = [:]
    private var decodes: [VariantKey: Task<UIImage, Error>] = [:]
    private var prefetchQueue: [VariantKey] = []
    private var queuedPrefetches: Set<VariantKey> = []
    private var runningPrefetches = 0
    private var generation = 0
    private let session: URLSession
    private let diskCache: DiskCache

    init(diskCache: DiskCache = .shared, session: URLSession? = nil) {
        self.diskCache = diskCache
        memory.totalCostLimit = Self.memoryByteLimit
        memory.countLimit = 600
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.default
            // DiskCache is the persistent cache; URLCache would only keep a second copy
            configuration.urlCache = nil
            configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
            configuration.timeoutIntervalForRequest = 20
            configuration.waitsForConnectivity = false
            self.session = URLSession(configuration: configuration)
        }
    }

    /// The largest decoded bitmap of `url` in memory, for a view's first frame before it is sized.
    func bestCached(_ url: URL) -> UIImage? {
        guard let list = variants[url] else { return nil }
        for entry in list {
            if let image = memory.object(forKey: entry.name) { return image }
        }
        variants[url] = nil
        return nil
    }

    /// A bitmap in memory big enough for `request`, or nil.
    func cached(_ url: URL, request: RemoteImageRequest) -> UIImage? {
        if let exact = memory.object(forKey: Self.name(url, request)) { return exact }
        guard let pixels = pixelSizes[url], let list = variants[url] else { return nil }
        let needed = request.requiredLongestSide(imagePixels: pixels)
        for entry in list where entry.longest >= needed {
            if let image = memory.object(forKey: entry.name) { return image }
        }
        return nil
    }

    /// Whether `image` (already shown) is sharp enough for `request`.
    func covers(_ image: UIImage, url: URL, request: RemoteImageRequest) -> Bool {
        guard let pixels = pixelSizes[url] else { return false }
        let longest = Int(max(image.size.width * image.scale, image.size.height * image.scale))
        return longest >= request.requiredLongestSide(imagePixels: pixels)
    }

    /// Drops the decoded bitmaps, for when the disk cache is cleared.
    func clearMemory() {
        memory.removeAllObjects()
        variants = [:]
        pixelSizes = [:]
    }

    /// A user clear also drops queued work; late completions cannot repopulate memory.
    func cancelPendingAndClearMemory() {
        generation += 1
        for task in downloads.values { task.cancel() }
        for task in decodes.values { task.cancel() }
        downloads = [:]
        decodes = [:]
        prefetchQueue = []
        queuedPrefetches = []
        runningPrefetches = 0
        clearMemory()
    }

    /// An error means every attempt failed.
    func image(for url: URL, request: RemoteImageRequest) async throws -> UIImage {
        if let cached = cached(url, request: request) { return cached }
        let key = VariantKey(url: url, request: request)
        return try await (decodes[key] ?? startDecode(key, priority: .userInitiated)).value
    }

    /// Warms memory (and disk) for `request` without a view; nothing happens for an image already
    /// in memory, and errors are dropped.
    func prefetch(_ urls: [URL], request: RemoteImageRequest) {
        guard request.bucket != RemoteImageRequest.unmeasured else { return }
        for url in urls {
            let key = VariantKey(url: url, request: request)
            guard cached(url, request: request) == nil, decodes[key] == nil,
                  !queuedPrefetches.contains(key)
            else { continue }
            queuedPrefetches.insert(key)
            prefetchQueue.append(key)
        }
        pumpPrefetches()
    }

    /// Downloads into the disk cache only (no decode), for images whose frame is not known yet.
    func prefetchData(_ urls: [URL]) {
        let generation = generation
        for url in urls where downloads[url] == nil {
            Task(priority: .utility) {
                guard generation == self.generation else { return }
                _ = try? await self.data(for: url)
            }
        }
    }

    private func pumpPrefetches() {
        while runningPrefetches < Self.maximumConcurrentPrefetches, !prefetchQueue.isEmpty {
            let key = prefetchQueue.removeFirst()
            queuedPrefetches.remove(key)
            guard cached(key.url, request: key.request) == nil else { continue }
            runningPrefetches += 1
            let generation = generation
            let task = decodes[key] ?? startDecode(key, priority: .utility)
            Task(priority: .utility) {
                _ = try? await task.value
                guard generation == self.generation else { return }
                self.runningPrefetches -= 1
                self.pumpPrefetches()
            }
        }
    }

    private func startDecode(_ key: VariantKey, priority: TaskPriority) -> Task<UIImage, Error> {
        let generation = generation
        let task = Task<UIImage, Error>(priority: priority) {
            defer { if generation == self.generation { self.decodes[key] = nil } }
            try Task.checkCancellation()
            let data = try await self.data(for: key.url)
            try Task.checkCancellation()
            let request = key.request
            // detached so the decode stays off the main actor
            let decoded = await Task.detached(priority: priority) {
                Self.decode(data, request: request)
            }.value
            try Task.checkCancellation()
            guard generation == self.generation else { throw CancellationError() }
            guard let decoded else {
                // a damaged file in the cache decodes to nothing; drop it so the next try downloads
                await self.diskCache.remove(key.url, kind: .images)
                throw LoadError.undecodable
            }
            self.store(decoded.image, pixelSize: decoded.pixelSize, for: key)
            return decoded.image
        }
        decodes[key] = task
        return task
    }

    private func store(_ image: UIImage, pixelSize: CGSize, for key: VariantKey) {
        let name = Self.name(key.url, key.request)
        let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
        memory.setObject(image, forKey: name, cost: cost)
        pixelSizes[key.url] = pixelSize
        let longest = Int(max(image.size.width * image.scale, image.size.height * image.scale))
        var list = variants[key.url, default: []].filter { $0.name != name }
        list.append((name, longest))
        list.sort { $0.longest > $1.longest }
        variants[key.url] = list
    }

    /// The image's bytes: from disk, else downloaded (with retries) and written to disk.
    private func data(for url: URL) async throws -> Data {
        if let running = downloads[url] { return try await running.value }
        let session = session
        let diskCache = diskCache
        let generation = generation
        let task = Task<Data, Error> {
            defer { if generation == self.generation { self.downloads[url] = nil } }
            try Task.checkCancellation()
            let diskGeneration = await diskCache.currentGeneration()
            if let stored = await diskCache.data(for: url, kind: .images) { return stored }
            var attempt = 0
            while true {
                do {
                    let data = try await Self.fetch(url, session: session)
                    try Task.checkCancellation()
                    do {
                        _ = try await diskCache.insert(data, for: url, kind: .images, generation: diskGeneration)
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        // A full or unavailable disk must not prevent showing a downloaded image.
                    }
                    try Task.checkCancellation()
                    return data
                } catch {
                    guard Self.isTransient(error), attempt < Self.retryDelays.count else { throw error }
                    try await Task.sleep(for: Self.retryDelays[attempt])
                    attempt += 1
                }
            }
        }
        downloads[url] = task
        return try await task.value
    }

    private nonisolated static func fetch(_ url: URL, session: URLSession) async throws -> Data {
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw LoadError.status(http.statusCode)
        }
        // a truncated body decodes to nothing; another attempt usually gets the whole image
        guard (CGImageSourceCreateWithData(data as CFData, nil).map(CGImageSourceGetCount) ?? 0) > 0 else {
            throw LoadError.undecodable
        }
        return data
    }

    nonisolated struct Decoded: Sendable {
        let image: UIImage
        let pixelSize: CGSize
    }

    /// Decodes `data` at the size `request` needs (ImageIO thumbnail, orientation applied,
    /// decoded now rather than at first draw).
    nonisolated static func decode(_ data: Data, request: RemoteImageRequest) -> Decoded? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions),
              CGImageSourceGetCount(source) > 0
        else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = (properties?[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue ?? 0
        let height = (properties?[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue ?? 0
        let orientation = (properties?[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        let pixelSize = (5...8).contains(orientation)
            ? CGSize(width: height, height: width)
            : CGSize(width: width, height: height)
        let longest = Int(max(pixelSize.width, pixelSize.height))
        let target = longest > 0 ? request.requiredLongestSide(imagePixels: pixelSize) : 0
        let thumbnailOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, target > 0 ? target : longest),
        ]
        if longest > 0,
           let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbnailOptions as CFDictionary) {
            return Decoded(image: UIImage(cgImage: thumbnail), pixelSize: pixelSize)
        }
        guard let image = UIImage(data: data) else { return nil }
        let prepared = image.preparingForDisplay() ?? image
        let size = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        return Decoded(image: prepared, pixelSize: size)
    }

    private static func name(_ url: URL, _ request: RemoteImageRequest) -> NSString {
        "\(request.bucket)|\(request.fills ? "fill" : "fit")|\(url.absoluteString)" as NSString
    }

    private nonisolated static func isTransient(_ error: Error) -> Bool {
        switch error {
        case LoadError.status(let code):
            return code == 408 || code == 429 || code >= 500
        case LoadError.undecodable:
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
