import Combine
import Foundation
import SwiftUI
import UIKit

/// When the push primer may ask: only while the OS permission is still undetermined, never over
/// another sheet or the paywall, at most `maximumShowings` times, `interval` apart, and never again
/// once accepted. The ledger lives in the host app's defaults.
nonisolated enum PushPrimerRules {
    static let maximumShowings = 3
    static let interval: TimeInterval = 3 * 24 * 60 * 60
    static let ledgerKey = "\(AppKitHost.storagePrefix).push-primer.v1"

    struct Ledger: Codable, Equatable, Sendable {
        var shown = 0
        var lastShownAt: Date?
        var accepted = false
    }

    static func parse(_ data: Data?) -> Ledger {
        guard let data, let ledger = try? JSONDecoder().decode(Ledger.self, from: data) else { return Ledger() }
        return Ledger(shown: max(0, ledger.shown), lastShownAt: ledger.lastShownAt, accepted: ledger.accepted)
    }

    static func shouldShow(_ ledger: Ledger, permission: PushPermissionState, otherSheetOpen: Bool, now: Date) -> Bool {
        guard permission == .undetermined, !otherSheetOpen else { return false }
        guard !ledger.accepted, ledger.shown < maximumShowings else { return false }
        guard let last = ledger.lastShownAt else { return true }
        return now.timeIntervalSince(last) >= interval
    }

    static func recordShowing(_ ledger: Ledger, now: Date) -> Ledger {
        Ledger(shown: ledger.shown + 1, lastShownAt: now, accepted: ledger.accepted)
    }

    static func recordAccepted(_ ledger: Ledger) -> Ledger {
        Ledger(shown: ledger.shown, lastShownAt: ledger.lastShownAt, accepted: true)
    }
}

/// The moment that earned the primer, named by the host (`reading_complete`, `study_complete`);
/// sent as the `source` of `push_primer.shown`.
nonisolated struct PushPrimerSource: RawRepresentable, Hashable, Sendable {
    let rawValue: String
    init(rawValue: String) { self.rawValue = rawValue }
}

/// Asks for the notification permission with a value-selling card before the OS alert. A moment
/// that earns it is `enqueue`d; the host presents it with `presentPending` once the learner is
/// back on a calm screen. Only `accept()` asks the OS (`PushRegistrar.register(prompt: true)`);
/// the start-up registration never prompts.
@MainActor
final class PushPrimerPresenter: ObservableObject {
    static let shared = PushPrimerPresenter()

    @Published var isPresented = false
    private(set) var source: PushPrimerSource?
    private(set) var pendingSource: PushPrimerSource?
    private var accepted = false
    var permission: any NotificationPermissionProviding = SystemNotificationPermissionProvider()
    var defaults: UserDefaults = .standard
    var activity: ActivityReporter = .disabled
    /// True while something else is in front (a sheet, the paywall, a guided tour). The default
    /// checks the kit's bottom sheets and the paywall; a host may add its own surfaces.
    var isBlocked: @MainActor () -> Bool = {
        !BottomSheetCoordinator.shared.openIDs().isEmpty || PaywallPresenter.shared.phase != .closed
    }

    func enqueue(_ source: PushPrimerSource) {
        pendingSource = source
    }

    func presentPending() async {
        guard let pendingSource else { return }
        self.pendingSource = nil
        await consider(pendingSource)
    }

    private func consider(_ source: PushPrimerSource) async {
        guard !isPresented else { return }
        let ledger = PushPrimerRules.parse(defaults.data(forKey: PushPrimerRules.ledgerKey))
        let now = Date()
        guard PushPrimerRules.shouldShow(
            ledger,
            permission: await permission.status(),
            otherSheetOpen: isBlocked(),
            now: now
        ) else { return }
        self.source = source
        accepted = false
        isPresented = true
        activity(.pushPrimerShown, ["source": .string(source.rawValue)])
        save(PushPrimerRules.recordShowing(ledger, now: now))
    }

    func accept() {
        accepted = true
        activity(.pushPrimerAccepted)
        save(PushPrimerRules.recordAccepted(PushPrimerRules.parse(defaults.data(forKey: PushPrimerRules.ledgerKey))))
        isPresented = false
        Task { await PushRegistrar.shared.register(prompt: true) }
    }

    func close() {
        if isPresented, !accepted { activity(.pushPrimerDismissed) }
        isPresented = false
    }

    func reset() {
        pendingSource = nil
        isPresented = false
    }

    private func save(_ ledger: PushPrimerRules.Ledger) {
        if let data = try? JSONEncoder().encode(ledger) { defaults.set(data, forKey: PushPrimerRules.ledgerKey) }
    }
}

/// The primer's words, supplied by the host in the learner's interface language.
struct PushPrimerCopy {
    struct Point: Identifiable {
        let id: String
        let text: String
        let symbol: String
    }

    let title: String
    let body: String
    let points: [Point]
    let footnote: String
}

/// The primer card: bell, title, body, the three things the learner gets, the host's two actions
/// (accept, not now) and the footnote. VoiceOver starts on the title.
struct PushPrimerView<Actions: View>: View {
    let copy: PushPrimerCopy
    @ViewBuilder let actions: () -> Actions

    @AccessibilityFocusState private var titleIsFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.four) {
            AppIcon(systemName: "bell.badge.fill", size: 28, weight: .semibold)
                .foregroundStyle(AppColor.accent)
                .frame(width: 56, height: 56)
                .background(AppColor.accentSoft, in: RoundedRectangle(cornerRadius: AppRadius.card))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: AppSpacing.two) {
                Text(copy.title)
                    .appText(AppType.title, size: 22, weight: .bold, lineHeight: 28)
                    .foregroundStyle(AppColor.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($titleIsFocused)
                Text(copy.body)
                    .appText(AppType.body, size: 15, lineHeight: 21)
                    .foregroundStyle(AppColor.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: AppSpacing.three) {
                ForEach(copy.points) { point in
                    HStack(spacing: AppSpacing.three) {
                        AppIcon(systemName: point.symbol, size: 20)
                            .foregroundStyle(AppColor.accent)
                            .frame(width: 24)
                            .accessibilityHidden(true)
                        Text(point.text)
                            .appText(AppType.body)
                            .foregroundStyle(AppColor.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .accessibilityElement(children: .combine)
                }
            }

            VStack(spacing: AppSpacing.two) {
                actions()
                Text(copy.footnote)
                    .appText(AppType.footnote)
                    .foregroundStyle(AppColor.textTertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
        }
        .padding(AppSpacing.five)
        .onAppear { titleIsFocused = true }
    }
}

/// The primer as a centred modal over a dimmed page; scrolls when it does not fit.
struct PushPrimerModal<Actions: View>: View {
    let copy: PushPrimerCopy
    @ViewBuilder let actions: () -> Actions

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black.opacity(0.42)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture {}
                    .accessibilityHidden(true)

                ViewThatFits(in: .vertical) {
                    PushPrimerView(copy: copy, actions: actions)
                        .fixedSize(horizontal: false, vertical: true)
                    ScrollView(showsIndicators: false) {
                        PushPrimerView(copy: copy, actions: actions)
                    }
                }
                .frame(maxWidth: 380)
                .frame(maxHeight: min(600, max(280, proxy.size.height - 2 * AppSpacing.five)))
                .background(AppColor.surfaceRaised, in: RoundedRectangle(cornerRadius: AppRadius.modal))
                .overlay {
                    RoundedRectangle(cornerRadius: AppRadius.modal)
                        .stroke(AppColor.separator, lineWidth: 1 / UIScreen.main.scale)
                }
                .shadow(color: .black.opacity(colorScheme == .dark ? 0.5 : 0.22), radius: 28, y: 14)
                .padding(AppSpacing.five)
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
                .accessibilityIdentifier("push-primer.modal")
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .ignoresSafeArea()
    }
}
