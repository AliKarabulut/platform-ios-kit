import Foundation

/// Debug-build hooks for an app's store-screenshot capture (QuizRead's `StoreDemoURLProtocol`).
/// Inert in the kit: an app with a capture mode replaces these answers in its own debug code.
nonisolated enum DemoCapture {
    /// True while a recorded demo pack replays; sockets stay closed and audio is muted.
    static var isActive: Bool { false }

    static func noteNarration(_ event: String, file: URL? = nil) {}
}
