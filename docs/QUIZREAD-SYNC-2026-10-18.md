# QuizRead → kit sync, 2026-10-18

Every `quiz-read-swift` commit since the kit's extraction point (`fa9d0f7`, 46 commits up to
`9257b64`), classified and mapped to the kit. `quiz-read-swift` had no uncommitted change.

Classes:

1. applies to code the kit owns (design system, sheet, screen frame, buttons, dialogs, images and
   caches, query, networking, localization, realtime, activity, push, audio, the data layers);
2. a generic improvement the kit should gain (a new shared component, or a fix made in a QuizRead
   screen whose bug class also lives in the kit or in QuizWord);
3. QuizRead-only product code.

A commit with parts in several classes lists them all; status is about its class 1 / 2 parts,
with the kit commit that carries it.

| Commit | Summary | Class | Kit target | Status |
| --- | --- | --- | --- | --- |
| `0129cae` | screen containers keep child accessibility identifiers | 3 (+2 sweep) | — (QuizWord `QWScreen`, sweep) | swept in QuizWord |
| `794353f` | onboarding refactor; store-demo capture; session replay; activity reporter | 1, 3 | `SessionReplay`, `ActivityReporter`, `AppRealtime`, audio `DemoCapture` hooks, `SelectionNarrationSource` | ported `bca6627`, `4921af4` (demo hooks were already `DemoCapture`; `RemoteImage` demo recording and `StoreDemoURLProtocol` stay QuizRead) |
| `22af45a` | no paywall from onboarding; session-replay tags; tour blocks touches | 1, 3 | `SessionReplay`, `PaywallPresenter`, `ProductTourOverlay` | ported `bca6627`, `0fb02bf`, `a882eea` |
| `66bb313` | push primer as a modal after a finished reading | 3 | — | n/a |
| `8509706` | app tour steps and quiz | 1, 3 | `ProductTourController`, `ProductTourOverlay` | ported `a882eea` |
| `74366c8` | tour single-tap hint, interaction frames | 1, 3 | `ProductTourHints`, `ProductTourOverlay`, `ProductTourStep` | ported `a882eea` |
| `aa70057` | resumable tour, suspend / resume | 1, 3 | `ProductTourController` | ported `a882eea` |
| `013e491` | tour resume prompt; sheet drag lock; dialog backdrop | 1, 3 | `ActivityEvents`, `AppBottomSheet`, `ConfirmationDialog`, `ProductTourOverlay` | ported `f7532fd`, `a882eea` (`ActivityEvents`, `ConfirmationDialog` and `start(at:)` came with `6460941`) |
| `998fc01` | per-step "try it" copy | 1, 3 | `ProductTourOverlay` (`ProductTourStrings.tryIt`) | ported `a882eea` |
| `72093a0` | default quiet hours 23:00–07:00; nullable field always sent | 1, 3 | `NotificationModels`, `NotificationsClient` | ported `84d58d5` |
| `ccd4e4b` | support conversations | 1, 3 | `SupportModels`, `SupportClient`, `APIEndpoint`, `APIClient`, `RealtimeEvents`, `NotificationModels` | already in kit `6460941` |
| `ff82329` | settings row count badge | 1 | `SettingsRows` | ported `78ac6c2` |
| `baff962` | sign-in sheet daily then every 3 days, up to 11; `PrimaryButton` font | 1, 3 | `SignInSheetRules`, `PrimaryButton` | ported `500fa28`, `e4bbf5f` |
| `3b4aacc` | subscription refresh queued behind a running request | 1, 3 | `SubscriptionStore` | ported `0fb02bf` |
| `bcdf1f1` | i18n import files removed | 3 | — | n/a |
| `868e343` | Xcode 27 project stamp | 3 | — | n/a |
| `9cb890a` | decks section | 3 | — | n/a |
| `427d198` | version bump | 3 | — | n/a |
| `80e4c67` | iPad orientations in the debug Info.plist | 3 | — | n/a |
| `2bf3914` | match board sized from the window, not the screen | 2 | `MatchBoardView` (+ QuizWord study screen) | ported `d24ef4a`; QuizWord study screen fixed |
| `026f364` | no automatic paywall for Plus; store entitlement; scheduled plan change; trial eligibility | 1, 3 | `SubscriptionModels`, `PaywallPresenter`, `QuotaGuard`, `RevenueCatPurchaseGateway`, `StorePlanCatalog`, `SubscriptionStore` | ported `0fb02bf`; QuizWord wires `isPlus` and says when a scheduled change starts |
| `78b5967` | spotlight hint; disabled toggle row explains itself | 1, 2, 3 | new `SpotlightHint`, `AppOverlayWindow`, `SettingsRows` | ported `78ac6c2` |
| `24f9f13` | one shared disk cache for audio and images | 1, 2, 3 | new `Core/Storage/DiskCache`, `NarrationAudioCache`, `RemoteImage` | ported `3da314e` |
| `0f7326c` | privacy manifests | 3 | — | n/a (app-level) |
| `dcd948b` | Xcode 27 recommended settings | 3 | — | n/a |
| `3cc0a92` | the `notification` i18n namespace for inbox texts | 1 | `LocalizationStore`, `TranslationBundleClient`, `TranslationBundlePersistence` | ported `65a9dbd` (QuizWord has no inbox yet) |
| `27f3244` | iPad footers over the keyboard | 1 | `AppScreen` | ported `141e048` |
| `6e674de` | field focus ring moves with the field | 1 | `AppFieldChrome` | ported `e4bbf5f` |
| `810378e` | iPad floating keyboard bar keeps its first height | 1 | `AppScreen` | ported `141e048` |
| `6d96bb0` | deck page on iPad; dictionary picker | 3 (+2) | — (bug class solved in `AppBottomSheet`, `89e9516`) | n/a |
| `89e9516` | sheets hosted the page in their own controller | 2 | `AppBottomSheet` (sheet hangs on its own layer) | ported `f7532fd` (the sheet hangs on its own layer, kit-wide) |
| `48178d1` | reading text kept out of screen captures | 2, 3 | new `DesignSystem/Components/Privacy/CaptureProtection` | ported `1d7015d` (component only; QuizWord does not protect any view) |
| `18654ca` | presence re-sent after a dropped socket; reconnect on a renewed session; one activity entry point | 1, 3 | `ActivityTracker`, `ActivityReporter`, `AppRealtime`, `RealtimeClient` | ported `bca6627`; QuizWord calls `sessionRenewed()` |
| `7bc3dfa` | narration audio session changed off the main thread | 1 | `NarrationAudioPlayer` | ported `4921af4` |
| `2c09ec0` | no listen buttons on dictionary examples | 3 | — | n/a |
| `69ff6b0` | dropdown trigger frame out of view state | 1 | `DropdownMenu` | ported `e4bbf5f` |
| `51832c4` | notification bundle test without sub-second time | 1 | `Tests/` | ported `c4d00e9` (namespace test) |
| `de41d61` | deck range from a calendar | 2, 3 | new `AppDateField` | ported `85e3e1a` (`AppDateField`; QuizWord has no date input) |
| `6f1d5ab` | date field in the form fields' chrome | 2, 3 | new `AppDateField` | ported `85e3e1a` |
| `7e5f48c` | dates and pickers in the app's language | 2 | `AppOverlayWindow` locale (+ QuizWord root) | ported `85e3e1a` (overlay window locale); QuizWord root sets the locale |
| `c5b5223` | quick test without multiple choice when words run short | 3 | — | n/a |
| `313acb6` | pressed header button not clipped | 1 | `AppScreen` | ported `141e048` |
| `fb1f855` | overlay visit ends and resumes with the app | 1 | `ActivityTracker`, `AppRealtime`, `RealtimeClient` | ported `bca6627` |
| `24a8cc3` | header buttons swell instead of the glass bulge | 1, 3 | `NavigationHeader` (`HeaderButtonStyle`) | ported `141e048` |
| `b1e6cc3` | own readings removed: `readings` quota and paywall source | 1, 3 | `SubscriptionModels`, `QuotaGuard`, `PaywallPresenter` | ported `0fb02bf` |
| `9257b64` | string catalogue state | 3 | — | n/a |

Not taken on purpose:

- `ActivityScreen.myReadings` / `my_readings.*` actions and the `my-readings` notification route:
  the backend vocabulary still has them; QuizRead dropping its feature does not remove them from
  the closed list.
- The store-demo recording in `RemoteImage` and the rest of `StoreDemoURLProtocol`: QuizRead's
  store-capture tooling (the kit keeps the inert `DemoCapture` hooks).

Also fixed while syncing: the onboarding draft and the support upload named a product in the kit
(`90b6140`); the kit gained `AppWindow.size` and a type-check stand-in for `SessionReplay`.

## Kit → QuizRead, open

- 2026-10-19 — `DevelopmentReset` + `DevelopmentResetSection` (Debug-only "Reset install") were
  lifted from QuizRead's `AppEnvironment` / `AppStore.resetInstallForDevelopment()` / Profile
  developer row. QuizRead keeps its own copy until it moves onto the kit; it can then adopt both,
  passing its App Group widget key as a `hostClears` step.
- 2026-10-19 — The media cache grew past QuizRead's copy: `RemoteImage` downsamples to its frame
  (`RemoteImageLoader` + `RemoteImageRequest`, ImageIO thumbnails, byte-capped memory cache),
  `ImagePrefetcher`, `NarrationClipMemo` (a repeat play skips `/narration/synthesize`, works
  offline), `AudioPrefetcher` and `MediaCache` (one size and clear; `DevelopmentReset` uses it).
  QuizRead keeps its own `DiskCache` / `RemoteImage` / `NarrationAudioCache` until it migrates;
  then it drops them for the kit's, keeps its store-demo image recording as a host hook, wires
  `memo` / `memoContext` into its `SelectionNarrationDependencies`, prefetches the next book pages'
  and Discover rails' covers with `ImagePrefetcher`, and its Settings cache row calls `MediaCache`.
