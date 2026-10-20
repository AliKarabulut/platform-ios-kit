import Foundation
import Testing
@testable import AppHost

@MainActor
struct AppTabBarScrollTests {
    @Test
    func upwardScrollRevealsTheBarFarFromTheTop() {
        let state = AppTabBarScrollState()
        state.scrolled(to: 0, isInteracting: false)
        state.scrolled(to: 200, isInteracting: true)
        #expect(state.isCompact)
        state.scrolled(to: 196, isInteracting: true)
        #expect(state.isCompact)
        state.scrolled(to: 191, isInteracting: true)
        #expect(!state.isCompact)
        state.scrolled(to: 200, isInteracting: true)
        #expect(state.isCompact)
    }

    @Test
    func programmaticOffsetsDoNotCompactAndReturningToTheTopExpands() {
        let state = AppTabBarScrollState()
        state.scrolled(to: 0, isInteracting: false)
        state.scrolled(to: 200, isInteracting: false)
        #expect(!state.isCompact)
        state.scrolled(to: 210, isInteracting: true)
        #expect(state.isCompact)
        state.scrolled(to: 100, isInteracting: false)
        #expect(state.isCompact)
        state.scrolled(to: 0, isInteracting: false)
        #expect(!state.isCompact)
    }

    @Test
    func smallReversalsDoNotAccumulateIntoAFlicker() {
        let state = AppTabBarScrollState()
        state.scrolled(to: 100, isInteracting: false)
        state.scrolled(to: 110, isInteracting: true)
        for _ in 0..<10 {
            state.scrolled(to: 107, isInteracting: true)
            state.scrolled(to: 110, isInteracting: true)
        }
        #expect(state.isCompact)
        state.scrolled(to: 102, isInteracting: true)
        #expect(!state.isCompact)
    }

    @Test
    func shortContentAndTopBounceStayExpanded() {
        let state = AppTabBarScrollState()
        for offset in [CGFloat(0), -40, 0, 10, 24, 0] {
            state.scrolled(to: offset, isInteracting: true)
            #expect(!state.isCompact)
        }
    }

    @Test
    func tabResetAndOtherTabsDoNotShareMotion() {
        let first = AppTabBarScrollState()
        let second = AppTabBarScrollState()
        first.scrolled(to: 0, isInteracting: false)
        first.scrolled(to: 200, isInteracting: true)
        #expect(first.isCompact)
        #expect(!second.isCompact)
        first.reset()
        #expect(!first.isCompact)
        first.scrolled(to: 200, isInteracting: false)
        #expect(!first.isCompact)
        first.scrolled(to: 210, isInteracting: true)
        #expect(first.isCompact)
        #expect(!second.isCompact)
    }
}
