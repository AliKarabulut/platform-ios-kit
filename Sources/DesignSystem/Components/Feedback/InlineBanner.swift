import SwiftUI

struct InlineBanner: View {
    enum Tone {
        case accent
        case success
        case warning
        case danger
        case neutral
    }

    struct Action {
        let title: String
        let perform: @MainActor () async -> Void
    }

    enum ActionPlacement {
        case trailing
        case below
    }

    let text: String
    var tone: Tone = .accent
    var action: Action?
    var actionPlacement: ActionPlacement = .trailing
    var dismissLabel: String?
    var onDismiss: (@MainActor () -> Void)?

    @State private var isBusy = false

    private static let minimumBusy: Duration = .milliseconds(600)

    var body: some View {
        Group {
            if actionPlacement == .below, let action {
                VStack(alignment: .leading, spacing: AppSpacing.one) {
                    HStack(alignment: .firstTextBaseline, spacing: AppSpacing.two) {
                        dot.alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                        message
                    }
                    actionButton(action)
                        .padding(.leading, 8 + AppSpacing.two - AppSpacing.one)
                }
            } else {
                HStack(spacing: AppSpacing.two) {
                    dot
                    message
                    if let action { actionButton(action) }
                    dismissButton
                }
            }
        }
        .padding(.horizontal, AppSpacing.three)
        .padding(.vertical, AppSpacing.two)
        .frame(minHeight: 48)
        .background(background, in: RoundedRectangle(cornerRadius: AppRadius.field))
        .accessibilityElement(children: .contain)
    }

    private var dot: some View {
        Circle()
            .fill(foreground)
            .frame(width: 8, height: 8)
            .accessibilityHidden(true)
    }

    private var message: some View {
        Text(text)
            .appText(AppType.footnote)
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func actionButton(_ action: Action) -> some View {
        Button {
            run(action)
        } label: {
            Text(action.title)
                .appText(AppType.subhead)
                .foregroundStyle(foreground)
                .opacity(isBusy ? 0 : 1)
                .overlay {
                    if isBusy { ProgressView().tint(foreground) }
                }
                .padding(.horizontal, AppSpacing.one)
                .frame(minHeight: AppLayout.minimumTouchTarget)
        }
        .buttonStyle(FadeButtonStyle(pressedOpacity: 0.5))
        .disabled(isBusy)
        .accessibilityLabel(action.title)
    }

    @ViewBuilder
    private var dismissButton: some View {
        if let onDismiss {
            Button {
                AppHaptics.play(.selection)
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15))
                    .foregroundStyle(foreground)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(FadeButtonStyle(pressedOpacity: 0.5))
            .accessibilityLabel(dismissLabel ?? AppOverlayStrings.close)
        }
    }

    private func run(_ action: Action) {
        guard !isBusy else { return }
        AppHaptics.play()
        isBusy = true
        Task {
            let start = ContinuousClock.now
            await action.perform()
            let left = Self.minimumBusy - (ContinuousClock.now - start)
            if left > .zero { try? await Task.sleep(for: left) }
            isBusy = false
        }
    }

    private var background: Color {
        switch tone {
        case .accent: AppColor.accentSoft
        case .success: AppColor.successSoft
        case .warning: AppColor.warningSoft
        case .danger: AppColor.dangerSoft
        case .neutral: AppColor.fillSecondary
        }
    }

    private var foreground: Color {
        switch tone {
        case .accent: AppColor.accent
        case .success: AppColor.success
        case .warning: AppColor.warning
        case .danger: AppColor.danger
        case .neutral: AppColor.textTertiary
        }
    }
}

struct OfflineBanner: View {
    let localize: @MainActor (_ key: String, _ fallback: String) -> String

    @ObservedObject private var network = NetworkMonitor.shared

    var body: some View {
        if network.isOffline {
            InlineBanner(
                text: localize("common.offlineBody", "Translation and audio resume when you are connected."),
                tone: .warning,
                action: .init(title: localize("common.retry", "Try again")) {
                    await NetworkMonitor.shared.refresh()
                }
            )
        }
    }
}

struct ErrorState: View {
    let localize: @MainActor (_ key: String, _ fallback: String) -> String
    var title: String?
    var message: String?
    var code: String?
    var isCompact = false
    var secondaryAction: ContentState.Action?
    let onRetry: (@MainActor () async -> Void)?

    @ObservedObject private var network = NetworkMonitor.shared
    @State private var retryRegistration: UUID?
    /// The latest retry the page gave, so a registration made earlier never runs a stale one.
    @State private var latestRetry = LatestRetry()

    var body: some View {
        let _ = latestRetry.handler = onRetry
        return ContentState(
            systemImage: network.isOffline ? "wifi.slash" : "exclamationmark.triangle",
            tone: network.isOffline ? .warning : .danger,
            title: network.isOffline
                ? localize("common.offlineTitle", "You’re offline")
                : (title ?? localize("errors.generic", "Content could not be loaded.")),
            message: network.isOffline
                ? localize("common.offlineBody", "Translation and audio resume when you are connected.")
                : (message ?? localize("errors.genericBody", "Check your connection and try again.")),
            code: code,
            primaryAction: onRetry.map { _ in
                .init(title: localize("common.retry", "Try again")) {
                    Task { await NetworkMonitor.shared.refresh() }
                }
            },
            secondaryAction: secondaryAction,
            isCompact: isCompact
        )
        .onAppear {
            guard let onRetry, retryRegistration == nil else { return }
            let latest = latestRetry
            latest.handler = onRetry
            retryRegistration = NetworkMonitor.shared.registerRetry { await latest.handler?() }
        }
        .onDisappear {
            if let retryRegistration { NetworkMonitor.shared.unregisterRetry(retryRegistration) }
            retryRegistration = nil
        }
    }
}

@MainActor
private final class LatestRetry {
    var handler: (@MainActor () async -> Void)?
}
