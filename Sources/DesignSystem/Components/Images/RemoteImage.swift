import SwiftUI
import UIKit

/// The one way an app shows a remote image. It measures the space it is given and asks
/// `RemoteImageLoader` for a bitmap of that size, so a 1024² artwork in a 58 pt row is decoded at
/// row size, not at full resolution; the bytes come from the shared `DiskCache` (offline after the
/// first view) and decoded bitmaps stay in memory, so scrolling back shows the image at once.
///
/// While nothing is decoded the frame shows the one placeholder colour (`AppColor.fillSecondary`)
/// with a shimmer (none under Reduce Motion); the image fades in. `.fill` (default) covers and
/// clips the frame; `.fit` shows the whole image (zoom), the placeholder only while loading.
struct RemoteImage: View {
    let url: URL?
    var contentMode: ContentMode

    init(url: URL?, contentMode: ContentMode = .fill) {
        self.url = url
        self.contentMode = contentMode
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        GeometryReader { proxy in
            Group {
                if let url {
                    RemoteImageContent(
                        url: url,
                        request: RemoteImageRequest(
                            pointSize: proxy.size,
                            scale: displayScale,
                            contentMode: contentMode
                        ),
                        reduceMotion: reduceMotion
                    )
                    .id(url)
                } else {
                    AppColor.fillSecondary
                }
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }
}

/// Retries a failed image when the connection comes back and every time the view reappears, so a
/// cover that failed once (or was cancelled mid-scroll) never stays empty. A larger frame later
/// (rotation, zoom) loads a larger bitmap without blanking the one shown.
private struct RemoteImageContent: View {
    let url: URL
    let request: RemoteImageRequest
    let reduceMotion: Bool

    @ObservedObject private var network = NetworkMonitor.shared
    @State private var image: UIImage?
    @State private var failed = false
    @State private var attempt = 0

    init(url: URL, request: RemoteImageRequest, reduceMotion: Bool) {
        self.url = url
        self.request = request
        self.reduceMotion = reduceMotion
        _image = State(initialValue: RemoteImageLoader.shared.bestCached(url))
    }

    var body: some View {
        ZStack {
            if request.contentMode == .fill || image == nil {
                AppColor.fillSecondary
            }
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: request.contentMode)
                    .transition(.opacity)
            } else if !failed, !reduceMotion {
                RemoteImageShimmer()
            }
        }
        .clipped()
        .task(id: LoadKey(bucket: request.bucket, attempt: attempt)) { await load() }
        .onChange(of: network.isOffline) { offline in
            if !offline, failed { attempt += 1 }
        }
    }

    private struct LoadKey: Equatable {
        let bucket: Int
        let attempt: Int
    }

    private func load() async {
        // Not laid out yet: wait for a real frame rather than decoding at full size.
        guard request.bucket != RemoteImageRequest.unmeasured else { return }
        if let image, RemoteImageLoader.shared.covers(image, url: url, request: request) { return }
        failed = false
        do {
            let loaded = try await RemoteImageLoader.shared.image(for: url, request: request)
            guard !Task.isCancelled else { return }
            if image == nil {
                withAnimation(.easeOut(duration: 0.15)) { image = loaded }
            } else {
                image = loaded
            }
        } catch {
            guard !Task.isCancelled else { return }
            if image == nil { failed = true }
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
