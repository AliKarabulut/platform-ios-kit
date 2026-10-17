import SwiftUI
import UIKit

@MainActor
final class ToastCenter: ObservableObject {
    static let shared = ToastCenter()

    enum Tone: Equatable, Sendable {
        case neutral
        case success
        case warning
        case danger
    }

    enum Duration: Equatable, Sendable {
        case automatic
        case seconds(Double)
        case persistent
    }

    struct Action {
        enum Style: Equatable {
            case link
            case button
        }

        let title: String
        var style: Style = .link
        let perform: @MainActor () -> Void
    }

    struct Toast: Identifiable {
        let id: Int
        let message: String
        let tone: Tone
        let duration: Duration
        let haptic: Bool
        let key: String?
        let action: Action?
    }

    @Published private(set) var queue: [Toast] = []
    private var nextID = 0
    private var timer: Task<Void, Never>?

    var active: Toast? { queue.first }

    private init() {}

    @discardableResult
    func show(
        _ message: String,
        tone: Tone = .neutral,
        duration: Duration = .automatic,
        haptic: Bool = true,
        key: String? = nil,
        action: Action? = nil
    ) -> Int {
        nextID += 1
        let toast = Toast(
            id: nextID, message: message, tone: tone, duration: duration,
            haptic: haptic, key: key, action: action
        )
        let previousActive = active?.id
        if let key, let index = queue.firstIndex(where: { $0.key == key }) {
            queue[index] = toast
        } else if queue.isEmpty {
            queue = [toast]
        } else {
            queue = [queue[0]] + Array(queue.dropFirst().suffix(1)) + [toast]
        }
        if active?.id != previousActive { activeChanged() }
        return toast.id
    }

    @discardableResult
    func showError(_ message: String, key: String? = nil) -> Int {
        show(message, tone: .danger, key: key)
    }

    func dismiss(id: Int? = nil) {
        let previousActive = active?.id
        if let id {
            queue.removeAll { $0.id == id }
        } else if !queue.isEmpty {
            queue.removeFirst()
        }
        if active?.id != previousActive { activeChanged() }
    }

    func runAction(of toast: Toast) {
        toast.action?.perform()
        dismiss(id: toast.id)
    }

    private func activeChanged() {
        timer?.cancel()
        timer = nil
        guard let toast = active else { return }
        playHaptic(for: toast)
        UIAccessibility.post(notification: .announcement, argument: toast.message)
        let base: Double
        switch toast.duration {
        case .persistent: return
        case let .seconds(value): base = value
        case .automatic: base = toast.action == nil ? 3.6 : 6.5
        }
        let seconds = UIAccessibility.isVoiceOverRunning ? max(base, 9) : base
        let id = toast.id
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.dismiss(id: id)
        }
    }

    private func playHaptic(for toast: Toast) {
        guard toast.haptic, toast.tone != .neutral else { return }
        let generator = UINotificationFeedbackGenerator()
        switch toast.tone {
        case .success: generator.notificationOccurred(.success)
        case .warning: generator.notificationOccurred(.warning)
        default: generator.notificationOccurred(.error)
        }
    }
}

struct ToastText {
    let localize: @MainActor (_ key: String, _ fallback: String) -> String
    let errorText: @MainActor (_ error: Error) -> String

    @MainActor
    func saveErrorText(_ error: Error, fallback: String? = nil) -> String {
        if error is BackendAPIError || error is APIClientError { return errorText(error) }
        return fallback ?? localize("settings.saveError", "This could not be saved. You can try again.")
    }
}

extension ToastCenter {
    static let settingsSaveKey = "settings-save"

    func showSaved(_ text: ToastText, message: String? = nil) {
        show(
            message ?? text.localize("settings.saved", "Saved"),
            tone: .success, duration: .seconds(2), haptic: false, key: Self.settingsSaveKey
        )
    }

    func showSaveFailed(_ error: Error, text: ToastText, fallback: String? = nil) {
        show(text.saveErrorText(error, fallback: fallback), tone: .danger, key: Self.settingsSaveKey)
    }
}

struct ToastLayer: View {
    @ObservedObject var center: ToastCenter
    let topInset: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack {
            if let toast = center.active {
                ToastCard(toast: toast, center: center)
                    .background {
                        GeometryReader { proxy in
                            Color.clear
                                .onAppear {
                                    AppOverlayWindow.toastFrame = proxy.frame(in: .global)
                                    AppOverlayWindow.toastFrameID = toast.id
                                }
                                .onChange(of: proxy.frame(in: .global)) { frame in
                                    guard AppOverlayWindow.toastFrameID == toast.id else { return }
                                    AppOverlayWindow.toastFrame = frame
                                }
                                .onDisappear {
                                    guard AppOverlayWindow.toastFrameID == toast.id else { return }
                                    AppOverlayWindow.toastFrame = nil
                                    AppOverlayWindow.toastFrameID = nil
                                }
                        }
                    }
                    .id(toast.id)
                    .transition(
                        reduceMotion
                            ? .identity
                            : .asymmetric(
                                insertion: .move(edge: .top).combined(with: .opacity)
                                    .animation(.easeOut(duration: 0.22)),
                                removal: .opacity.animation(.easeIn(duration: 0.16))
                            )
                    )
            }
            Spacer(minLength: 0)
        }
        .padding(.top, max(topInset, AppSpacing.three) + AppSpacing.two)
        .padding(.horizontal, AppSpacing.four)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: center.active?.id)
    }
}

private struct ToastCard: View {
    let toast: ToastCenter.Toast
    @ObservedObject var center: ToastCenter

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Image(systemName: symbol)
                    .font(.system(size: 19))
                    .foregroundStyle(color)
                    .frame(width: 34, height: 34)
                    .background(background, in: RoundedRectangle(cornerRadius: AppRadius.field))
                    .accessibilityHidden(true)
                Text(toast.message)
                    .appText(AppType.subhead, weight: .medium)
                    .foregroundStyle(AppColor.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(AppSpacing.three)
                    .accessibilityIdentifier("toast")
                if let action = toast.action, action.style == .link {
                    Button {
                        AppHaptics.play()
                        center.runAction(of: toast)
                    } label: {
                        Text(action.title)
                            .appText(AppType.subhead)
                            .foregroundStyle(AppColor.accent)
                            .padding(.horizontal, AppSpacing.two)
                            .frame(minHeight: AppLayout.minimumTouchTarget)
                    }
                    .buttonStyle(FadeButtonStyle(pressedOpacity: 0.55))
                    .accessibilityIdentifier("toast.action")
                }
                Button {
                    AppHaptics.play(.selection)
                    center.dismiss(id: toast.id)
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 15))
                        .foregroundStyle(AppColor.textTertiary)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(FadeButtonStyle(pressedOpacity: 0.5))
                .accessibilityLabel(AppOverlayStrings.close)
                .accessibilityIdentifier("toast.close")
            }
            .frame(minHeight: 58)

            if let action = toast.action, action.style == .button {
                Button {
                    AppHaptics.play()
                    center.runAction(of: toast)
                } label: {
                    Text(action.title)
                        .appText(AppType.headline)
                        .foregroundStyle(AppColor.accentInk)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, AppSpacing.four)
                        .frame(maxWidth: .infinity, minHeight: AppLayout.minimumTouchTarget)
                        .background(AppColor.accent, in: RoundedRectangle(cornerRadius: AppRadius.button))
                }
                .buttonStyle(FadeButtonStyle(pressedOpacity: 0.8))
                .accessibilityIdentifier("toast.action")
                .padding(.trailing, AppSpacing.three)
                .padding(.bottom, AppSpacing.three)
            }
        }
        .padding(.leading, AppSpacing.three)
        .frame(maxWidth: 560)
        .background(AppColor.surfaceRaised, in: RoundedRectangle(cornerRadius: AppRadius.card))
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.card)
                .stroke(AppColor.separator, lineWidth: 1 / UIScreen.main.scale)
        }
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.4 : 0.14), radius: 12, y: 4)
        .accessibilityElement(children: .contain)
    }

    private var symbol: String {
        switch toast.tone {
        case .neutral: "info.circle.fill"
        case .success: "checkmark.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .danger: "xmark.octagon.fill"
        }
    }

    private var color: Color {
        switch toast.tone {
        case .neutral: AppColor.accent
        case .success: AppColor.success
        case .warning: AppColor.warning
        case .danger: AppColor.danger
        }
    }

    private var background: Color {
        switch toast.tone {
        case .neutral: AppColor.accentSoft
        case .success: AppColor.successSoft
        case .warning: AppColor.warningSoft
        case .danger: AppColor.dangerSoft
        }
    }
}
