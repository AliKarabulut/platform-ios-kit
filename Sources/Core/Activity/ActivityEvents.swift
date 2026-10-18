import Foundation

/// The backend's closed activity vocabulary (`platform-backend/src/modules/activity/domain/
/// activity-event.domain.ts`), shared by every app. The backend drops a screen or action name it
/// does not know (add it there first) and any prop string with a space.
nonisolated enum ActivityScreen: String, CaseIterable, Sendable {
    case welcome
    case onboarding
    case levelTest = "level_test"
    case home
    case discover
    case library
    case dictionary
    case cards
    case profile
    case paywall
    case signinSheet = "signin_sheet"
    case notifications
    case myReadings = "my_readings"
    case widgets
    case reading
    case readingResume = "reading_resume"
    case readingNew = "reading_new"
    case readingComplete = "reading_complete"
    case settings
    case study
    case deck
    case deckNew = "deck_new"
    case dictionaryEntry = "dictionary_entry"
    case set
    case discoverSection = "discover_section"
    case requests
    case requestNew = "request_new"
    case onboardingIntro = "onboarding_intro"
    case accountStanding = "account_standing"
    case legal
    // Shared vocabulary-learning surfaces (QuizWord and later learning apps).
    case search
    case word
    case theme
    case studyResult = "study_result"
    case exercise
    case game
    case gameLobby = "game_lobby"
    case gameQuestion = "game_question"
    case gameResult = "game_result"
    case gameHistory = "game_history"
    case profileEdit = "profile_edit"
    case account
    case preference
}

nonisolated enum ActivityAction: String, CaseIterable, Sendable {
    case appStart = "app.start"
    case appForeground = "app.foreground"
    case appBackground = "app.background"
    case authSignIn = "auth.sign_in"
    case authSignInStart = "auth.sign_in_start"
    case authSignInCancel = "auth.sign_in_cancel"
    case authSignInError = "auth.sign_in_error"
    case authSignOut = "auth.sign_out"
    case authGuestStart = "auth.guest_start"
    case onboardingStep = "onboarding.step"
    case onboardingAnswer = "onboarding.answer"
    case onboardingBack = "onboarding.back"
    case onboardingLevelTestStart = "onboarding.level_test_start"
    case onboardingCompleted = "onboarding.completed"
    case onboardingSubmitError = "onboarding.submit_error"
    case appTourStart = "app_tour.start"
    case appTourStep = "app_tour.step"
    case appTourResumePromptShown = "app_tour.resume_prompt_shown"
    case appTourResumeAccepted = "app_tour.resume_accepted"
    case appTourResumeDeclined = "app_tour.resume_declined"
    case appTourCompleted = "app_tour.completed"
    case appTourSkipped = "app_tour.skipped"
    case levelTestStart = "level_test.start"
    case levelTestCompleted = "level_test.completed"
    case paywallPackageTap = "paywall.package_tap"
    case paywallClose = "paywall.close"
    case signinSheetSkip = "signin_sheet.skip"
    case purchaseStart = "purchase.start"
    case purchaseSuccess = "purchase.success"
    case purchaseCancel = "purchase.cancel"
    case purchaseError = "purchase.error"
    case purchaseRestoreStart = "purchase.restore_start"
    case purchaseRestoreSuccess = "purchase.restore_success"
    case purchaseRestoreEmpty = "purchase.restore_empty"
    case purchaseRestoreError = "purchase.restore_error"
    case subscriptionRedeemCode = "subscription.redeem_code"
    case subscriptionManage = "subscription.manage"
    case discoverTabChange = "discover.tab_change"
    case discoverCategorySelect = "discover.category_select"
    case discoverWeeklySetTap = "discover.weekly_set_tap"
    case discoverSetTap = "discover.set_tap"
    case discoverReadingTap = "discover.reading_tap"
    case discoverShelfOpen = "discover.shelf_open"
    case searchSubmit = "search.submit"
    case readingComplete = "reading.complete"
    case readingQuizShowAnswers = "reading.quiz_show_answers"
    case translationRequest = "translation.request"
    case ttsPlay = "tts.play"
    case dictionarySaveWord = "dictionary.save_word"
    case settingsChange = "settings.change"
    case notificationOpen = "notification.open"
    case pushPrimerShown = "push_primer.shown"
    case pushPrimerAccepted = "push_primer.accepted"
    case pushPrimerDismissed = "push_primer.dismissed"
    case requestBoxOpen = "request_box.open"
    case requestSubmit = "request.submit"
    case authSessionInvalidated = "auth.session_invalidated"
    case authSignOutError = "auth.sign_out_error"
    case appBootstrapError = "app.bootstrap_error"
    case appBootstrapRetry = "app.bootstrap_retry"
    case appUpdateRequiredShown = "app.update_required_shown"
    case deepLinkOpen = "deep_link.open"
    case deepLinkUnresolved = "deep_link.unresolved"
    case onboardingIntroStart = "onboarding.intro_start"
    case onboardingIntroHaveAccount = "onboarding.intro_have_account"
    case onboardingLoadError = "onboarding.load_error"
    case onboardingLoadRetry = "onboarding.load_retry"
    case onboardingVoicePreview = "onboarding.voice_preview"
    case accountDeleteStart = "account.delete_start"
    case accountDeleteSuccess = "account.delete_success"
    case accountDeleteCancel = "account.delete_cancel"
    case accountDeleteError = "account.delete_error"
    case guestDataDeleteBillingWarning = "guest_data.delete_billing_warning"
    case settingsChangeError = "settings.change_error"
    case settingsClearAudioCache = "settings.clear_audio_cache"
    case settingsVoicePreview = "settings.voice_preview"
    case paywallPlansError = "paywall.plans_error"
    case paywallPlansRetry = "paywall.plans_retry"
    case paywallUnavailableShown = "paywall.unavailable_shown"
    case paywallLegalOpen = "paywall.legal_open"
    case paywallCtaTap = "paywall.cta_tap"
    case purchaseSyncTimeout = "purchase.sync_timeout"
    case quotaExceeded = "quota.exceeded"
    case quotaNarrationFallback = "quota.narration_fallback"
    case quotaUpgradeTap = "quota.upgrade_tap"
    case subscriptionRedeemCodeResult = "subscription.redeem_code_result"
    case subscriptionRedeemCodeSuccess = "subscription.redeem_code_success"
    case subscriptionRestoreCustomerCenter = "subscription.restore_customer_center"
    case subscriptionDuplicateWarning = "subscription.duplicate_warning"
    case accountStandingActionTap = "account_standing.action_tap"
    case accountStandingAcknowledgeError = "account_standing.acknowledge_error"
    case accountStandingSupportSubmit = "account_standing.support_submit"
    case accountStandingSupportError = "account_standing.support_error"
    case accountStandingRegistrationBlocked = "account_standing.registration_blocked"
    case legalLoadError = "legal.load_error"
    case supportFaqOpen = "support.faq_open"
    case supportFaqItemOpen = "support.faq_item_open"
    case supportTicketSubmit = "support.ticket_submit"
    case supportTicketError = "support.ticket_error"
    case requestSubmitError = "request.submit_error"
    case pushPermissionResult = "push_permission.result"
    case pushRegisterError = "push.register_error"
    case profileLoadError = "profile.load_error"
    case readingStart = "reading.start"
    case readingProgress = "reading.progress"
    case readingExit = "reading.exit"
    case readingLoadError = "reading.load_error"
    case readingRetry = "reading.retry"
    case readingEmptyContent = "reading.empty_content"
    case readingLockedHit = "reading.locked_hit"
    case readingSave = "reading.save"
    case readingFavorite = "reading.favorite"
    case readingResumeResolve = "reading.resume_resolve"
    case readerJumpToPage = "reader.jump_to_page"
    case readerPageView = "reader.page_view"
    case readerTranslationHide = "reader.translation_hide"
    case readerWordSelect = "reader.word_select"
    case readerSelectionDismiss = "reader.selection_dismiss"
    case translationError = "translation.error"
    case translationRetry = "translation.retry"
    case ttsPause = "tts.pause"
    case ttsResume = "tts.resume"
    case ttsSkip = "tts.skip"
    case ttsRateChange = "tts.rate_change"
    case ttsClose = "tts.close"
    case ttsEnded = "tts.ended"
    case ttsError = "tts.error"
    case ttsGate = "tts.gate"
    case readingQuizStart = "reading.quiz_start"
    case readingQuizRetry = "reading.quiz_retry"
    case readingCompleteSelectAll = "reading_complete.select_all"
    case readingCompleteNextTap = "reading_complete.next_tap"
    case readingCompleteHomeTap = "reading_complete.home_tap"
    case readingCompleteLoadError = "reading_complete.load_error"
    case libraryFilterChange = "library.filter_change"
    case libraryHide = "library.hide"
    case libraryLoadError = "library.load_error"
    case libraryEmptyCta = "library.empty_cta"
    case libraryReadingOpen = "library.reading_open"
    case myReadingsAddTap = "my_readings.add_tap"
    case myReadingsCreate = "my_readings.create"
    case myReadingsUpdate = "my_readings.update"
    case myReadingsSaveError = "my_readings.save_error"
    case myReadingsFileError = "my_readings.file_error"
    case myReadingsDelete = "my_readings.delete"
    case myReadingsEditTap = "my_readings.edit_tap"
    case dictionaryFilterChange = "dictionary.filter_change"
    case dictionarySelectMode = "dictionary.select_mode"
    case dictionaryDeleteWords = "dictionary.delete_words"
    case dictionaryCreateDeckTap = "dictionary.create_deck_tap"
    case dictionaryStudyTap = "dictionary.study_tap"
    case dictionaryEmptyCta = "dictionary.empty_cta"
    case dictionaryLoadError = "dictionary.load_error"
    case dictionaryFavorite = "dictionary.favorite"
    case dictionaryNoteSave = "dictionary.note_save"
    case dictionaryEtymologyOpen = "dictionary.etymology_open"
    case studyStart = "study.start"
    case studyComplete = "study.complete"
    case studyAbandon = "study.abandon"
    case studyFinishEarly = "study.finish_early"
    case studyStartRefused = "study.start_refused"
    case studyFallback = "study.fallback"
    case studyError = "study.error"
    case studyRetry = "study.retry"
    case studyPlayAgain = "study.play_again"
    case studySetupStart = "study.setup_start"
    case deckCreate = "deck.create"
    case deckCreateError = "deck.create_error"
    case deckNewTap = "deck.new_tap"
    case deckBuilderContinue = "deck.builder_continue"
    case deckRename = "deck.rename"
    case deckDelete = "deck.delete"
    case deckCardAdd = "deck.card_add"
    case deckCardRemove = "deck.card_remove"
    case deckMutationError = "deck.mutation_error"
    case homeContinueReadingTap = "home.continue_reading_tap"
    case homeRecommendationTap = "home.recommendation_tap"
    case homeIntroCardOpen = "home.intro_card_open"
    case homeIntroCardDismiss = "home.intro_card_dismiss"
    case homeShowAll = "home.show_all"
    case homeVocabularyOpen = "home.vocabulary_open"
    case homeVocabularyStudy = "home.vocabulary_study"
    case homeLibraryOpen = "home.library_open"
    case homeLoadError = "home.load_error"
    case notificationMarkAllRead = "notification.mark_all_read"
    case notificationReadError = "notification.read_error"
    case liveActivityStart = "live_activity.start"
    case liveActivityEnd = "live_activity.end"
    case discoverLevelSelect = "discover.level_select"
    case discoverLoadError = "discover.load_error"
    case levelTestAnswer = "level_test.answer"
    case levelTestAbandon = "level_test.abandon"
    case levelTestResultApply = "level_test.result_apply"
    case levelTestResultDismiss = "level_test.result_dismiss"
    case levelTestError = "level_test.error"
    case widgetInstalled = "widget.installed"
}

nonisolated enum ActivitySourceKind: String, CaseIterable, Sendable {
    case reading
    case book
    case set
    case deck
    case dictionaryEntry = "dictionary_entry"
    case notification
}

nonisolated enum ActivityLeaveReason: String, Sendable {
    case navigated
    case backgrounded
    case completed
}

nonisolated enum ActivityPropValue: Equatable, Sendable {
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)

    var json: JSONValue {
        switch self {
        case let .string(value): .string(value)
        case let .int(value): .integer(Int64(value))
        case let .double(value): .number(value)
        case let .bool(value): .bool(value)
        }
    }
}

typealias ActivityProps = [String: ActivityPropValue]

nonisolated struct ActivityContext: Equatable, Sendable {
    var detail: String?
    var sourceKind: ActivitySourceKind?
    var sourceID: String?

    init(detail: String? = nil, sourceKind: ActivitySourceKind? = nil, sourceID: String? = nil) {
        self.detail = detail
        self.sourceKind = sourceKind
        self.sourceID = sourceID
    }
}
