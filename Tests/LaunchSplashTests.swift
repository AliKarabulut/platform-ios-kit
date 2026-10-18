import Testing
@testable import AppHost

@MainActor
struct LaunchSplashTests {
    @Test
    func readyBeforeTheIntroEndsLeavesWhenTheIntroEnds() {
        let model = LaunchSplashModel(skip: false)
        #expect(model.stage == .launchFrame)
        #expect(model.stage.covers)
        model.markReady()
        model.introFinished()
        #expect(model.stage == .launchFrame)
        model.begin()
        #expect(model.stage == .intro)
        model.introFinished()
        #expect(model.stage == .exiting)
        model.exitFinished()
        #expect(model.stage == .finished)
    }

    @Test
    func slowStartupHoldsUntilReady() {
        let model = LaunchSplashModel(skip: false)
        model.begin()
        model.introFinished()
        #expect(model.stage == .holding)
        model.exitFinished()
        #expect(model.stage == .holding)
        model.markReady()
        #expect(model.stage == .exiting)
    }

    @Test
    func skippedSplashIsFinishedFromTheStart() {
        let model = LaunchSplashModel(skip: true)
        #expect(model.stage == .finished)
        model.markReady()
        model.begin()
        model.introFinished()
        #expect(model.stage == .finished)
        #expect(!model.stage.covers)
    }

    @Test
    func readinessIsNotUndoneAndRepeatsAreHarmless() {
        let model = LaunchSplashModel(skip: false)
        model.begin()
        model.introFinished()
        model.markReady()
        model.markReady()
        model.introFinished()
        #expect(model.stage == .exiting)
        #expect(model.isReady)
    }
}
