import SwiftUI
import Testing
import UIKit
@testable import AppHost

@MainActor
struct CaptureProtectionTests {
    @Test
    func contentIsDrawnInsideTheSecureCanvas() throws {
        let controller = CaptureShieldController(rootView: AnyView(Text("page")))
        controller.loadViewIfNeeded()

        // A new iOS that renames the canvas fails here first, before a release ships unprotected.
        #expect(controller.isProtecting)
        let canvas = try #require(controller.view.subviews.first)
        #expect(String(describing: type(of: canvas)).contains("CanvasView"))
        #expect(canvas.subviews.count == 1)
    }

    @Test
    func protectedContentStaysVisibleDuringCapture() {
        let controller = CaptureShieldController(rootView: AnyView(Text("page")))
        controller.loadViewIfNeeded()

        #expect(!controller.isContentHidden)
    }

    @Test
    func withoutTheCanvasContentHidesOnlyWhileCaptured() {
        let controller = CaptureShieldController(rootView: AnyView(Text("page")), findsCanvas: false)
        controller.loadViewIfNeeded()

        #expect(!controller.isProtecting)
        #expect(!controller.isContentHidden)
        controller.setCaptured(true)
        #expect(controller.isContentHidden)
        controller.setCaptured(false)
        #expect(!controller.isContentHidden)
    }
}
