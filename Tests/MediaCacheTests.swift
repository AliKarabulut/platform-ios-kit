import Foundation
import SwiftUI
import Testing
import UIKit
@testable import AppHost

@Suite("Media cache", .serialized)
struct MediaCacheTests {
    @Test("A frame's longest side in pixels is rounded up to a bucket; huge frames decode at full size")
    func buckets() {
        #expect(RemoteImageRequest(pointSize: CGSize(width: 58, height: 58), scale: 3).bucket == 192)
        #expect(RemoteImageRequest(pointSize: CGSize(width: 343, height: 193), scale: 3).bucket == 1_536)
        #expect(RemoteImageRequest(pointSize: CGSize(width: 1_000, height: 800), scale: 3).bucket == RemoteImageRequest.original)
        #expect(RemoteImageRequest(pointSize: .zero, scale: 3).bucket == RemoteImageRequest.unmeasured)
    }

    @Test("Fill covers the bucket with the shorter side, fit fits the longer side, never above the image")
    func requiredSides() {
        let cover = CGSize(width: 1_280, height: 720)
        let fill = RemoteImageRequest(pointSize: CGSize(width: 64, height: 64), scale: 2)
        let fit = RemoteImageRequest(pointSize: CGSize(width: 64, height: 64), scale: 2, contentMode: .fit)
        #expect(fill.requiredLongestSide(imagePixels: cover) == 228)
        #expect(fit.requiredLongestSide(imagePixels: cover) == 128)
        #expect(RemoteImageRequest.fullSize().requiredLongestSide(imagePixels: cover) == 1_280)
        let large = RemoteImageRequest(pointSize: CGSize(width: 600, height: 600), scale: 3)
        #expect(large.requiredLongestSide(imagePixels: cover) == 1_280)
    }

    @Test("A 1024² artwork is decoded at the row's size, not its own")
    func downsamples() throws {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 1_024, height: 1_024), format: {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return format
        }())
        let data = try #require(renderer.image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1_024, height: 1_024))
        }.pngData())
        let request = RemoteImageRequest(pointSize: CGSize(width: 58, height: 58), scale: 3)

        let decoded = try #require(RemoteImageLoader.decode(data, request: request))

        #expect(decoded.pixelSize == CGSize(width: 1_024, height: 1_024))
        #expect(decoded.image.cgImage?.width == 192)
    }

    @Test("A remembered clip answers only while its audio is on disk, per user and voice")
    func clipMemo() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("MediaCacheTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let disk = DiskCache(directory: root)
        let memo = NarrationClipMemo(diskCache: disk)
        let audio = try #require(URL(string: "https://cdn.example/shared/audio/words/run.mp3"))
        let context = NarrationClipMemo.Context(scope: "user-1", voice: "female")
        let key = NarrationClipMemo.Key(context: context, language: "en", text: "run")

        await memo.remember(NarrationClip(audioURL: audio), for: key)
        #expect(await memo.clip(for: key) == nil)

        try await disk.insert(Data([1, 2, 3]), for: audio, kind: .audio)
        #expect(await memo.clip(for: key)?.audioURL == audio)

        let otherUser = NarrationClipMemo.Key(
            context: NarrationClipMemo.Context(scope: "user-2", voice: "female"), language: "en", text: "run"
        )
        let otherVoice = NarrationClipMemo.Key(
            context: NarrationClipMemo.Context(scope: "user-1", voice: "male"), language: "en", text: "run"
        )
        #expect(await memo.clip(for: otherUser) == nil)
        #expect(await memo.clip(for: otherVoice) == nil)

        await memo.clear()
        #expect(await memo.clip(for: key) == nil)
    }
}
