import XCTest
@testable import AppHost

/// When the sign-in sheet offers itself to a guest (SIGNIN-U2) and which interface languages lay
/// out right to left (L10N-U2).
final class SignInRulesAndDirectionTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func context(guest: Bool = true, reading: Bool = false, sheet: Bool = false, worth: Bool = true) -> SignInSheetRules.Context {
        SignInSheetRules.Context(isGuest: guest, readingInProgress: reading, otherSheetOpen: sheet, now: now, worthKeeping: worth)
    }

    func testAnAccountNeverSeesTheSheetAndAGuestAlwaysWhenAsking() {
        for source in SignInSheetSource.allCases {
            XCTAssertFalse(SignInSheetRules.shouldShow(source, ledger: .init(), context: context(guest: false)))
        }
        let spent = SignInSheetLedger(shown: SignInSheetRules.maximumAutomaticShowings, lastShownAt: nil, onboardingShown: true)
        XCTAssertTrue(SignInSheetRules.shouldShow(.profile, ledger: spent, context: context(sheet: true)))
        XCTAssertTrue(SignInSheetRules.shouldShow(.onboardingLink, ledger: spent, context: context()))
    }

    func testAutomaticShowingsAreCappedSpacedAndHeldBack() {
        XCTAssertTrue(SignInSheetRules.shouldShow(.onboarding, ledger: .init(), context: context()))
        XCTAssertFalse(SignInSheetRules.shouldShow(.onboarding, ledger: .init(onboardingShown: true), context: context()))
        XCTAssertFalse(SignInSheetRules.shouldShow(.purchase, ledger: .init(), context: context(sheet: true)),
                       "never over another sheet")
        XCTAssertFalse(SignInSheetRules.shouldShow(
            .purchase, ledger: .init(shown: SignInSheetRules.maximumAutomaticShowings), context: context()
        ))

        XCTAssertFalse(SignInSheetRules.shouldShow(.appOpen, ledger: .init(), context: context(worth: false)),
                       "nothing worth keeping yet")
        XCTAssertFalse(SignInSheetRules.shouldShow(.appOpen, ledger: .init(), context: context(reading: true)))
        // Once a day for the first showings, then every three days.
        let today = SignInSheetRules.recordShowing(.init(), source: .appOpen, now: now)
        XCTAssertEqual(today.shown, 1)
        XCTAssertFalse(SignInSheetRules.shouldShow(.appOpen, ledger: today, context: context()), "once a day")
        let yesterday = SignInSheetRules.recordShowing(.init(), source: .appOpen, now: now.addingTimeInterval(-86_400))
        XCTAssertTrue(SignInSheetRules.shouldShow(.appOpen, ledger: yesterday, context: context()))
        let later = SignInSheetLedger(
            shown: SignInSheetRules.dailyShowings,
            lastShownAt: ISO8601DateFormatter().string(from: now.addingTimeInterval(-2 * 86_400)),
            onboardingShown: true
        )
        XCTAssertFalse(SignInSheetRules.shouldShow(.appOpen, ledger: later, context: context()), "two days is too soon later on")
        let older = SignInSheetLedger(
            shown: SignInSheetRules.dailyShowings,
            lastShownAt: ISO8601DateFormatter().string(from: now.addingTimeInterval(-3 * 86_400)),
            onboardingShown: true
        )
        XCTAssertTrue(SignInSheetRules.shouldShow(.appOpen, ledger: older, context: context()))

        XCTAssertEqual(SignInSheetRules.recordShowing(.init(), source: .profile, now: now), .init(), "an asked sheet is not counted")
        XCTAssertTrue(SignInSheetRules.hasSomethingWorthKeeping(dictionaryEntries: 5, completedReadings: 0))
        XCTAssertFalse(SignInSheetRules.hasSomethingWorthKeeping(dictionaryEntries: 4, completedReadings: 0))
        XCTAssertEqual(SignInSheetRules.sourceAfterPaywall(paywallSource: "onboarding", purchased: false), .onboarding)
        XCTAssertEqual(SignInSheetRules.sourceAfterPaywall(paywallSource: "profile", purchased: true), .purchase)
        XCTAssertNil(SignInSheetRules.sourceAfterStoreGrant(wasPlus: true, isPlus: true))
        XCTAssertEqual(SignInSheetRules.parseLedger(Data(#"{"shown":-3,"onboardingShown":true}"#.utf8)).shown, 0)
        XCTAssertEqual(SignInSheetRules.parseLedger(nil), .init())
    }

    func testRightToLeftLanguagesMirrorTheLayout() {
        for code in ["ar", "he", "ur", "fa", "ar-SA"] {
            XCTAssertEqual(TextDirection.layoutDirection(of: code), .rightToLeft, code)
        }
        for code in ["en", "de", "tr", "ja", "zh-Hans"] {
            XCTAssertEqual(TextDirection.layoutDirection(of: code), .leftToRight, code)
        }
    }
}
