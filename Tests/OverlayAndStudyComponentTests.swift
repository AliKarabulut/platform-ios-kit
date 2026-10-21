import XCTest
@testable import AppHost

/// The kit's shared overlays and study components: the bottom-sheet coordinator, the paywall's
/// presentation order, the toast queue, the swipe deck's gesture and the match board (test plan
/// § 8 rows bottom sheet, toast, match board, swipe deck, `PaywallPresenter`).
@MainActor
final class OverlayAndStudyComponentTests: XCTestCase {
    override func setUp() async throws {
        try await super.setUp()
        while ToastCenter.shared.active != nil { ToastCenter.shared.dismiss() }
    }

    override func tearDown() async throws {
        while ToastCenter.shared.active != nil { ToastCenter.shared.dismiss() }
        try await super.tearDown()
    }

    // MARK: Bottom sheet

    func testContentFittingIncludesSafeAreaAndCapsTallContent() {
        let configuration = AppBottomSheetConfiguration(contentInteraction: .scrolls, fitsContent: true)
        let compact = configuration.fitting(
            contentHeight: 420.2, containerHeight: 900, safeAreaTop: 59, safeAreaBottom: 34
        )
        XCTAssertEqual(compact.detents, [.height(455)])
        XCTAssertEqual(compact.initialDetent, .height(455))
        XCTAssertEqual(compact.contentInteraction, .scrolls)

        let tall = configuration.fitting(
            contentHeight: 1_400, containerHeight: 900, safeAreaTop: 59, safeAreaBottom: 34
        )
        XCTAssertEqual(tall.detents, [.height(810)])
        XCTAssertEqual(tall.fitting(
            contentHeight: 200, containerHeight: 900, safeAreaTop: 59, safeAreaBottom: 34
        ).detents, [.height(234)], "hiding optional content shrinks a previously capped panel")

        let shortWindow = configuration.fitting(
            contentHeight: 1_400, containerHeight: 300, safeAreaTop: 40, safeAreaBottom: 0
        )
        XCTAssertEqual(shortWindow.detents, [.height(260)])
    }

    func testContentFittingKeepsFixedSheetsAndWaitsForValidMeasurements() {
        let fixed = AppBottomSheetConfiguration(detents: [.height(460), .fraction(0.9)])
        XCTAssertEqual(fixed.fitting(
            contentHeight: 200, containerHeight: 900, safeAreaTop: 0, safeAreaBottom: 34
        ), fixed)

        let fitted = AppBottomSheetConfiguration(fitsContent: true, maximumContentHeightRatio: 2)
        XCTAssertEqual(fitted.maximumContentHeightRatio, 0.9)
        for height in [CGFloat.zero, -1, .nan, .infinity] {
            XCTAssertEqual(fitted.fitting(
                contentHeight: height, containerHeight: 900, safeAreaTop: 0, safeAreaBottom: 34
            ), fitted)
        }
        XCTAssertEqual(fitted.fitting(
            contentHeight: 200, containerHeight: 0, safeAreaTop: 0, safeAreaBottom: 0
        ), fitted)
    }

    func testOneSheetAtATimeASecondWaitsForTheFirstToClose() {
        let coordinator = BottomSheetCoordinator()
        var dismissals: [String] = []
        var presented: [String] = []
        coordinator.register(id: "setup") { dismissals.append("setup") }
        XCTAssertEqual(coordinator.openIDs(), ["setup"])
        XCTAssertFalse(coordinator.isSettled(id: "setup"), "a sheet is moving until it reports otherwise")
        coordinator.setMotion(.settled, for: "setup")
        XCTAssertTrue(coordinator.isSettled())

        let request = coordinator.requestPresentation(id: "paywall") { presented.append("paywall") }
        XCTAssertEqual(dismissals, ["setup"], "the open sheet is asked to close")
        XCTAssertTrue(presented.isEmpty)
        coordinator.unregister(id: "setup")
        XCTAssertEqual(presented, ["paywall"], "the waiting sheet opens once the other has gone")
        request.cancel()

        coordinator.register(id: "a") {}
        let cancelled = coordinator.requestPresentation(id: "b") { presented.append("b") }
        cancelled.cancel()
        coordinator.unregister(id: "a")
        XCTAssertEqual(presented, ["paywall"], "a cancelled request never opens")

        coordinator.requestPresentation(id: "c") { presented.append("c") }
        XCTAssertEqual(presented.last, "c", "with nothing open it opens at once")
    }

    // MARK: Paywall presentation

    func testThePaywallOpensAtOnceIgnoresARepeatAndQueuesWhileClosing() {
        let presenter = PaywallPresenter(coordinator: BottomSheetCoordinator())
        var dismissals: [PaywallPresenter.Dismissal] = []
        let subscription = presenter.onAfterDismiss { dismissals.append($0) }

        XCTAssertEqual(presenter.present(source: .quotaStudy), .opened)
        XCTAssertEqual(presenter.phase, .open)
        XCTAssertEqual(presenter.present(source: .profile), .ignored, "one paywall at a time")
        XCTAssertEqual(presenter.source, .quotaStudy)

        presenter.completePurchase()
        XCTAssertEqual(presenter.phase, .closing)
        XCTAssertEqual(presenter.present(source: .quotaGames), .queued)
        presenter.didDismiss()
        XCTAssertEqual(presenter.phase, .open, "the queued request opens after the dismissal")
        XCTAssertEqual(presenter.source, .quotaGames)
        XCTAssertTrue(dismissals.isEmpty, "a dismissal that opens the next paywall is not reported")

        presenter.close()
        presenter.didDismiss()
        XCTAssertEqual(dismissals, [PaywallPresenter.Dismissal(source: .quotaGames, purchased: false)])
        subscription.cancel()
    }

    func testThePaywallClosesAnOpenSheetFirstAndHandsOff() async {
        let coordinator = BottomSheetCoordinator()
        let presenter = PaywallPresenter(coordinator: coordinator, waitTimeout: .seconds(5), settleDelay: .milliseconds(10))
        var closed = false
        coordinator.register(id: "game-setup") { closed = true }

        XCTAssertEqual(presenter.present(source: .quotaGames), .queued)
        XCTAssertEqual(presenter.phase, .waiting)
        XCTAssertTrue(closed, "the game sheet is asked to close")
        coordinator.unregister(id: "game-setup")
        let deadline = Date().addingTimeInterval(2)
        while presenter.phase != .open, Date() < deadline { try? await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(presenter.phase, .open)

        var handedOff = false
        presenter.closeHandingOff { handedOff = true }
        XCTAssertFalse(handedOff)
        presenter.didDismiss()
        XCTAssertTrue(handedOff)
        XCTAssertEqual(presenter.phase, .closed)
    }

    // MARK: Toast

    func testAToastKeyReplacesAndTheQueueKeepsTheActiveAndTheNewest() {
        let center = ToastCenter.shared
        center.show("first", haptic: false)
        center.show("second", haptic: false)
        center.show("third", haptic: false)
        XCTAssertEqual(center.queue.map(\.message), ["first", "second", "third"])
        center.show("fourth", haptic: false)
        XCTAssertEqual(center.queue.map(\.message), ["first", "third", "fourth"], "the active toast stays, the oldest waiting one goes")

        center.show("saved 1", haptic: false, key: "save")
        center.show("saved 2", haptic: false, key: "save")
        XCTAssertEqual(center.queue.filter { $0.key == "save" }.map(\.message), ["saved 2"])

        center.dismiss()
        XCTAssertEqual(center.active?.message, "fourth")
    }

    func testAToastActionRunsOnceAndDismissesTheToast() {
        let center = ToastCenter.shared
        var runs = 0
        center.show("Spent", tone: .warning, haptic: false, action: ToastCenter.Action(title: "Get Plus", style: .button, perform: { runs += 1 }))
        let toast = try? XCTUnwrap(center.active)
        guard let toast else { return }
        center.runAction(of: toast)
        XCTAssertEqual(runs, 1)
        XCTAssertNil(center.active, "the toast is gone, so its action cannot run twice")
        XCTAssertEqual(center.showError("Oops"), center.active?.id)
        XCTAssertEqual(center.active?.tone, .danger)
    }

    // MARK: Swipe deck

    func testTheSwipeThresholdsAndTheButtonsRequest() {
        XCTAssertEqual(SwipeGesture.decision(translation: SwipeGesture.triggerDistance, predictedEnd: SwipeGesture.triggerDistance, forward: 1), true)
        XCTAssertNil(SwipeGesture.decision(translation: SwipeGesture.triggerDistance - 1, predictedEnd: SwipeGesture.triggerDistance, forward: 1), "snaps back")
        XCTAssertEqual(SwipeGesture.decision(translation: -SwipeGesture.flickDistance, predictedEnd: -SwipeGesture.flickDistance - SwipeGesture.flickVelocity, forward: 1), false)
        XCTAssertNil(SwipeGesture.decision(translation: SwipeGesture.flickDistance - 1, predictedEnd: 500, forward: 1))

        var fling = SwipeFling()
        fling.request(true)
        let first = fling
        fling.request(true)
        XCTAssertNotEqual(first, fling, "the same answer twice is still a new request")
        XCTAssertTrue(fling.isKnown)
        fling.request(false)
        XCTAssertFalse(fling.isKnown)
    }

    // MARK: Match board

    private func game() -> MatchGame {
        MatchGame(pairs: [
            MatchGame.Pair(id: "a", term: "dog", meaning: "köpek"),
            MatchGame.Pair(id: "b", term: "cat", meaning: "kedi"),
        ], shuffle: { $0 })
    }

    func testAWrongPairFlashesThenResetsAndLosesItsPoint() {
        var board = game() // tiles: dog, köpek, cat, kedi
        XCTAssertEqual(board.choose(0), .selected)
        XCTAssertEqual(board.choose(0), .deselected, "a second tap on a tile lets it go")
        _ = board.choose(0)
        XCTAssertEqual(board.choose(3), .mismatched(first: 0, second: 3))
        XCTAssertTrue(board.isWrong(0))
        XCTAssertEqual(board.choose(1), .ignored, "nothing is picked while the flash runs")
        board.settleMismatch(first: 0, second: 3)
        XCTAssertTrue(board.selected.isEmpty)
        XCTAssertFalse(board.isWrong(0))

        XCTAssertEqual(board.choose(0), .selected)
        XCTAssertEqual(board.choose(1), .matched(pairID: "a"))
        XCTAssertEqual(board.choose(0), .ignored, "a matched tile is done")
        _ = board.choose(2)
        _ = board.choose(3)
        XCTAssertTrue(board.isComplete)
        XCTAssertEqual(
            board.results, [MatchResult(pairID: "a", isCorrect: false), MatchResult(pairID: "b", isCorrect: false)],
            "both tiles of the wrong pair lost their point"
        )
        let stats = board.stats(elapsedSeconds: 4.2)
        XCTAssertEqual(stats.errorCount, 1)
        XCTAssertEqual(stats.penaltySeconds, 1)
        XCTAssertEqual(stats.durationSeconds, 5, "the penalty second is added")
        XCTAssertEqual(stats.scorePercent, 0)
    }

    func testBoardsSplitByThePairLimit() {
        XCTAssertEqual(MatchBoard.pairLimit(shortestSide: 390), 6)
        XCTAssertEqual(MatchBoard.pairLimit(shortestSide: 820), 10)
        let groups = MatchBoard.groups(count: 14, limit: 6)
        XCTAssertEqual(groups.reduce(0) { $0 + $1.count }, 14)
        XCTAssertTrue(groups.allSatisfy { $0.count <= 6 })
        XCTAssertEqual(groups.first?.lowerBound, 0)
        XCTAssertTrue(MatchBoard.groups(count: 0, limit: 6).isEmpty)
    }
}
