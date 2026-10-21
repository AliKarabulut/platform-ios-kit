# platform-ios-kit

The shared native iOS layer of the platform's SwiftUI apps: design system, core boundaries
(networking, auth, keychain, localization, query cache, realtime, activity, push, audio, legal) and
the data layers of platform capabilities every product uses (account standing, subscriptions,
level assessment, onboarding, support and reports, notifications, legal documents).

It is extracted from `quiz-read-swift` (2026-10-15). QuizWord (`quiz-word-swift`) compiles it
from day one; QuizRead moves onto it in a separate piece of work.

## How an app uses it

The kit is a **shared source folder**, not a Swift package module: an app's XcodeGen target lists
it as a second source path, so the files compile inside the app target with the app's settings
(Swift 6, complete concurrency checking, default `MainActor` isolation, warnings as errors).

```yaml
targets:
  MyApp:
    sources:
      - path: MyApp
      - path: ../platform-ios-kit/Sources
```

The app must link the kit's third-party packages (GoogleSignIn, FloatingPanel, Clarity,
RevenueCat, RevenueCatUI — exact versions in `quiz-word-swift/project.yml`) and supply the
**host contract** — two types the kit's sources name:

| Type | What it holds | Reference |
| --- | --- | --- |
| `AppKitHost` | storage prefix (UserDefaults keys, Keychain accounts, cache files), cache folder name, `Logger` subsystem, store product id prefix | `HostStubs/AppKitHost.swift` |
| `AppTheme` | every semantic colour as a light/dark `ThemeColor` pair | `HostStubs/AppTheme.swift` |

Copy both reference files into the app and set the product's values. A storage value never
changes after a release (the previous build's data would be orphaned).

The app also ships `BundledStrings.en.json` (its client translation file's English column, an
i18next tree) for `AppStrings`, the one way a view reads interface text.

Stored account-field updates use `AuthSessionPersistence.updateUser(userID:transform:)`.
It checks the current identity, merges the accepted field into the latest session, and saves in
one actor turn without suspension. Hosts must call that operation once instead of awaiting a
separate load and save; a delayed response for a replaced account is ignored and refreshed tokens
are preserved. An accepted nullable avatar URL may clear the previous value.

## Rules

- Nothing in `Sources/` names a product. A product-specific value is a host-contract member.
- A view gets every visible and accessibility string from its caller or from `AppStrings`.
- `Scripts/typecheck.sh` type-checks the kit alone against `HostStubs/` (files that import a
  third-party package are checked by each app's build). Run it after every kit change, then build
  every app that compiles the kit.
- The activity vocabulary (`Core/Activity/ActivityEvents.swift`) mirrors the backend's closed list
  in `platform-backend/src/modules/activity/domain/activity-event.domain.ts`; add a name there first.
- Shared overlays carry stable accessibility identifiers for UI tests, never derived from copy:
  `sheet.<id>` (a presented `appBottomSheet`), `dialog.root` / `dialog.confirm` / `dialog.cancel`,
  `toast` / `toast.action` / `toast.close`, `dropdown.menu` and each item's `identifier`
  (`dropdown.item.<id>` by default), `nav.back` / `nav.action`.
- A screen gets Apple / Google credentials through `ProviderCredentialProviding`
  (`NativeProviderCredentials` in a running app, a canned provider in a test), never by building
  `NativeProviderAuthenticator` / `AppleReauthenticator` inline.
- `Tests/` holds product-free XCTest files. Each app's unit-test target lists it as a second source
  path and aliases the app module as `AppHost` (`OTHER_SWIFT_FLAGS: -module-alias AppHost=<App>`),
  so a kit test writes `@testable import AppHost`.
- Debug-only capture hooks go through `Core/Diagnostics/DemoCapture.swift`, inert here.
- Every app ends its Profile page with the Debug-only **Developer → Reset install** row
  (`DesignSystem/Components/Settings/DevelopmentResetSection.swift`) over
  `Core/Diagnostics/DevelopmentReset.swift`: the guest is deleted on the server (a registered
  account signed out), then the session, install id, query cache, `DiskCache`, the kit's files and
  the app's UserDefaults domain are wiped; app-only stores (an App Group key) are `hostClears`. The
  app builds it in its composition root under `#if DEBUG`, keeps it `nil` otherwise, and restarts
  its root as a fresh guest afterwards. Both files are `#if DEBUG`, so a Release binary has
  neither; the row's copy is fixed English developer text (the one exception to caller-supplied
  strings).
- Interface-language settings use `InterfaceLocalesClient` and `InterfaceLocalesStore`
  (`Core/Localization`): the catalogue is public, the selected language is saved through the
  authenticated settings route, and only an accepted response commits `AppLanguagePreference`.
  The `system` marker stays on the device; the server receives the offered device language or the
  catalogue default. The host observes `AppLanguagePreference.didChange`, activates its
  `LocalizationStore`, and invalidates only queries whose values contain localized names. A
  language change never clears active game, study, navigation or account state. Existing hosts
  retain their established preference keys when adapting this pattern.
- The app sets `.environment(\.locale, Locale(identifier: <interface language>))` at its root,
  beside the layout direction: system-formatted dates, `AppDateField` and the overlay window's
  toasts and dialogs follow it, never the device's language.
- An animated launch splash goes through `LaunchSplashHost` (`DesignSystem/Components/Splash/`):
  the app passes its readiness (`isReady`), whether to skip (a UI-test launch) and its intro length,
  and draws the art from the `LaunchSplashContext` it is given (stage, start, speed — compute each
  frame from `elapsed(at:)`), starting from the launch screen's exact frame (`UILaunchScreen` colour
  and image). Before the intro the host waits briefly for readiness and steady frames; it plays a
  slow start's intro faster, holds while the app is not ready, fades under Reduce Motion, and draws
  the splash in the system appearance the launch screen used.
- Size a layout from `AppWindow.size`, never `UIScreen.main.bounds` (an iPad window can be resized
  or split).
- Images and audio load only through the kit's media cache (see "Media cache" below); an app
  never uses `AsyncImage`, its own `URLSession` image fetch or `AVPlayer(url:)` for them.
- `appBottomSheet` hangs its panel on a layer of its own over the modified view, so a page may
  carry its own sheets; the layer takes touches only while the sheet is up. `onDismiss` runs as
  the sheet starts to hide, `onDismissed` once it has finished: push the next page from there, never
  in the same tick as the close. Keep a sheet's `id` and content unchanged while it hides.
  The controller mounts hidden and owns the presentation / dismissal animations directly;
  dragging reports state through its delegate. Reduce Motion suppresses the slide.
- Opt into content fitting with `AppBottomSheetConfiguration(fitsContent: true)`, and apply
  `.appBottomSheetContentHeight()` to the natural content stack **inside** its `ScrollView`,
  after all top/horizontal/bottom padding. Use one marker, an eager stack/grid, and no minimum
  height based on the viewport. The presenter adds its optional title scaffold and bottom safe
  area, then caps the result at `maximumContentHeightRatio` (default and hard ceiling: 0.9),
  leaving the rest scrollable. Do not also add external top padding or bottom safe-area padding.
  The single content tree mounts hidden; opening waits for a measurement from that presentation
  generation before moving. Later content, locale, window and Dynamic Type changes resize the
  panel with a short spring, suppressed under Reduce Motion or disabled UIKit animations.
  The native controller owns the live measurement and applies anchor updates directly, including
  changes inside the separately hosted content. Its own bounds/safe area define the height cap;
  opening tasks must never reinstall a captured pre-measurement configuration. The marker asks
  for the stack's ideal vertical size so a constrained viewport cannot hide lower controls from
  the measurement. Native geometry changes and wrapper updates reconcile on the next actor turn.
  Fixed-detent sheets remain the default. See native guide 96; this addition was source-reviewed
  only, with native compilation and rendered verification left to an authorized host build.
- A pushed page that hides the navigation bar gets the edge swipe back from `AppScreen` (placement
  `.pushed`) or `appInteractivePop()`; the swipe is refused on a stack's root and during a transition.
- An `AppScreen` tab footer reserves the floating tab bar's clearance below its action. The scroll
  content then uses the ordinary footer gap, so that clearance is counted once. Features never
  add their own tab-bar padding (see `~/ai-documents/rehber/96-native-swiftui-ui-primitives-localization-widget.md`).
- A tab root owns an `AppTabBarScrollState`, supplies it to its page with
  `.environment(\.appTabBarScrollState, state)`, and applies `.appScrollResponsiveTabBar(state)`
  to its floating bar before outer padding. `AppScreen` reports user scrolling independently of
  refresh: downward travel compacts after 24 pt from the top, upward travel reveals anywhere,
  with 8 pt of directional hysteresis. The observer clamps bounce to the scrollable range;
  programmatic changes only update the baseline (returning to the top also expands). The host
  resets on tab activation and return from a pushed page. Keep the state scoped to that root,
  away from destinations and sheets. The bar alone observes changes; page/footer clearance stays
  fixed. Reduce Motion, VoiceOver and accessibility text sizes keep the bar full size. The old
  refresh-only `scrolledPastTopAction` is replaced by this contract.
- Activity goes through `ActivityTracker.action` (held while the socket is down); an app passes
  its `SessionReplay` to `AppRealtime` and `ActivityReporter`, and calls
  `AppRealtime.sessionRenewed()` after a sign-in that keeps the same user and install.
- A "N people online" figure comes only from `LiveAudienceClient` (`Features/LiveAudience`, the
  backend's `GET /live-audience`): the server's real count of who is live now (1 is 1, never
  rounded), the same for every reader. `online == nil` (nobody live, a stale count, an area the
  app lacks) shows no number — the view words something else, never "0 online" and never a
  number of its own.
- The paywall is opened only through `PaywallPresenter.present(source:)`; features gate Free-plan
  actions with `QuotaGuard.shared.allow(_:)` and `QuotaGuard.shared.handleError(_:)`
  (`Features/Subscription/Presentation/`). The app draws the paywall screen in a host modifier,
  with its own copy and benefits.
  The app sets `PaywallPresenter.shared.isPlus` and `onSkippedForPlus`: an app-opened paywall never
  shows for a Plus reader, and `.onboarding` never opens one.

## Provider sign-in surfaces

`DesignSystem/Components/Auth/AuthSurface.swift` carries the first app's provider-panel layout:
an inline error, caller-supplied Apple control, `AuthButton.google` with the vector brand mark,
optional secondary content and a wrapping footer. `AppSignInSheet` adds a compact heading, one
scroll view and an explicit close action. All copy and accessibility identifiers come from the
host; `identifierPrefix` defaults to `auth`. The host owns credentials, analytics, pending provider,
server errors and successful dismissal. Never introduce a second account or guest-linking store
inside the presentation component.

Present the content through the host's existing `appBottomSheet` using
`AppBottomSheetConfiguration.signIn(accessibilityText:)`: 460 pt initially, expandable to 90%,
starting expanded at accessibility text sizes. Do not also add the presenter's title/subtitle or
top padding; the shared content owns them and lets the heading scroll with large text. Pass a
localized `loadingLabel`. Both provider actions and the close button disable while busy.
The host may use the native Apple button or an existing `AuthButton.apple` wired to its injected
credential provider. Keep provider cancellation silent and retain the host's optional guest bearer
exchange. See `~/ai-documents/rehber/96-native-swiftui-ui-primitives-localization-widget.md`.
This extraction was source-reviewed only; native compilation and rendered review remain host work.

## Media cache: the one way an app loads images and audio

Everything is product-free and shared by every app; an app only decides which URLs to prefetch
and when. The pattern: `~/ai-documents/rehber/94-native-swiftui-uygulama-temeli.md` § 8e.

| Piece | File | What it does |
| --- | --- | --- |
| `DiskCache` | `Core/Storage/DiskCache.swift` | One on-device folder (`Caches/DiskCache`) for downloaded files, a folder per kind (`audio`, `images`), files named by the SHA-256 of their URL, one budget: 300 MB, 30 days since last use, then least recently used; prunes every 16 MB written. |
| `RemoteImage(url:contentMode:)` | `DesignSystem/Components/Images/RemoteImage.swift` | Every remote picture. Measures its frame and asks for a bitmap of that size (a 1024² artwork in a 58 pt row decodes at 192 px); one placeholder colour + shimmer (none under Reduce Motion), 0.15 s fade-in; a larger bitmap already in memory shows at once (no flash on scrolling back); retries on reappearance and when the network returns. `.fill` (default) covers and clips, `.fit` shows the whole image (zoom). `CoverImage` draws through it. |
| `RemoteImageLoader` | `.../Images/RemoteImageLoader.swift` | Bytes from `DiskCache` (else downloaded with retries and stored); ImageIO thumbnail decode off the main actor at the bucketed frame size (`RemoteImageRequest`: 64 … 2048 px, larger = original); decoded bitmaps in an `NSCache` capped at 160 MB; one download per URL and one decode per (URL, size) however many views ask. URLCache is off for these requests (`DiskCache` is the persistent copy). |
| `ImagePrefetcher` | `.../Images/ImagePrefetcher.swift` | `prefetch(urls:targetSize:)` decodes upcoming images at the frame they will be drawn in (the next rows of a list — `upcoming(_:after:ahead:url:)` for a row's `onAppear` —, the next card, a game's picture); `prefetchData(urls:)` only downloads. Four at a time, utility priority, cached URLs cost nothing. |
| `NarrationAudioCache` | `Core/Audio/NarrationAudioCache.swift` | The audio resolver (`NarrationAudioResolving`): `resolve` downloads a clip into `DiskCache` and answers the local file; `playableURL` answers the local file when cached (else the remote URL to stream); `prefetch` downloads in the background. |
| `NarrationClipMemo` | `Core/Audio/NarrationClipMemo.swift` | Remembers which clip `/narration/synthesize` answered for a text, per signed-in user and voice; a repeat — also offline — plays the cached file with no request. Answers only while the audio file is on disk. Pass `memo` and `memoContext` in `SelectionNarrationDependencies`. |
| `AudioPrefetcher` | `Core/Audio/AudioPrefetcher.swift` | `prefetch(urls:)` (known audio URLs, e.g. a read-aloud's full audio) and `prefetchRemembered(texts:language:context:)` (the next cards' words this user already heard). Never asks for a new clip: that would charge the allowance for a text nobody tapped. |
| Playback | `Core/Audio/NarrationOutput.swift` | One output per app: a clip plays from its local file (`AVAudioPlayer`), a full-audio range streams through one reused `AVPlayer` (`playStream(fromMS:toMS:)`), the device voice is the fallback. |
| `MediaCache` | `Core/Storage/MediaCache.swift` | `sizeBytes()` and `clear()` of all of the above; a "clear cache" row calls it; `DevelopmentReset` runs it. Clear cancels queued/running image work and invalidates old disk writers, so late image/audio downloads cannot restore cleared files. New requests may cache media again. |

## Layout

```
Sources/
  DesignSystem/   tokens, controls, AppScreen frame, bottom sheet, toast, dialogs, menus, settings rows,
                  study modes (match board, swipe deck)
  Core/           networking, auth, security, localization (AppStrings), query, realtime, activity,
                  push, audio, legal, analytics, subscriptions quota, text
  Features/       data layers (models, clients, stores) of shared platform capabilities
HostStubs/        the host contract's reference implementation (QuizRead's values)
Scripts/          typecheck.sh, type-check stand-ins for third-party-importing files
docs/             syncs from the first app (QUIZREAD-SYNC-<date>.md: each commit, its class and kit target)
Tests/            product-free XCTest files, compiled by each app's unit-test target
```

## Badges

`Sources/Features/Badges/BadgeClient.swift` is the app-scoped catalogue/refresh/equip contract. `BadgeStore` scopes responses to an account generation, treats capability404 as unavailable, and never invents earned state. `load(apiClient:userID:)` performs explicit reconciliation; `equip(_:)` accepts only an earned selection or nil and waits for the server answer. The host provides localized labels; returned catalogue titles/descriptions are server-localized. Profile fields have separate owners and accepted changes stay saved if a later field fails. Source policy: `../platform-backend/doc/modules/badges-module.md`.

## Avatar catalogue

`Features/Avatars/AvatarClient.swift` is the optional `avatars` capability's product-free client
and paged store. It searches the assigned catalogue by keywords, loads 40 rows at a time using
server cursor pagination, and selects only a catalogue id (`PUT /avatars/me`); the server returns
the canonical global account image URL. Hosts render it through `RemoteImage` and persist the
server response in their auth-session snapshot with `replacingAvatarURL`. Search changes drop
older result generations; loading, error and empty presentation remain the host's responsibility.

## Notifications inbox

`Features/Notifications/Store/NotificationInboxStore.swift` composes the existing
`NotificationsClientProtocol`, `QueryClient` and notification models without product values.
The host calls `sessionChanged(identity:)` as authentication changes, `refreshUnread` on session
start/foreground/new notification, and `load`/`loadMore` from its inbox. The store provides grouped
rows, cursor deduplication, server-confirmed read operations, unread count and failure state.
A session generation rejects old account responses; a page generation rejects pages superseded
by refresh/read mutations. The injected badge closure is the host's OS boundary; no push-permission
request is needed to read an inbox. Hosts own navigation and their localized screen controls.

Use `NotificationTextRenderer` with the notification namespace from `LocalizationStore` and the
host's bundled English fallback. It handles staff message literals, scalar interpolation,
snake/camel aliases, reserved app name and unknown-key fallback. `NotificationKind.wireValue`
preserves backend kinds, including unknown ones, for the host's deep-link and analytics contracts.


## Locked-setting guidance

`SettingsToggleRow(isDisabled:onDisabledTap:)` can explain the prerequisite for a blocked choice.
Register the enabling control with `productTourTarget`, then present `SpotlightHintCenter` with
localized copy and its real action. The caller brings an off-screen target into view before
measurement and dismisses on page/scene changes. The hint uses the tour finger (static under
Reduce Motion); its target is an accessible button (`spotlight.target`), with a separate dismissal
surface (`spotlight.dismiss`). Dismissal invalidates pending measurement, so navigation cannot
resurrect a stale hint. See native guide 96 for settings/overlay composition. Source reviewed only;
no native build, compilation, typecheck or tests were run for this refinement.

## Selection translation intent (2026-10-22)

`AppTextSelection.translationOperation` describes intent: double-tap sets `lexical`; toolbar,
selection and whole-block Translate use `plain`. `TextTranslationClient.usesExplicitOperation`
is opt-in and defaults to false, so existing hosts omit the optional backend `operation` and
retain their AI behavior. An opted-in host sends the selection intent, never a vendor name.
The backend owns both ordered chains and all fallback decisions. Source reviewed only; native
validation remains host-owner work. See guide 98 in `~/ai-documents/rehber/`.
