import SwiftUI

enum AuthLoadingProvider: Equatable {
    case apple
    case google
}

/// Provider layout shared by welcome pages and account-linking sheets. The host supplies Apple's
/// control and all copy; credential acquisition, analytics and account state stay with the host.
struct AuthSurface<AppleButton: View, Secondary: View, Footer: View>: View {
    let googleTitle: String
    var loadingLabel = ""
    var errorMessage: String?
    var loadingProvider: AuthLoadingProvider?
    var isDisabled = false
    var identifierPrefix = "auth"
    @ViewBuilder let appleButton: () -> AppleButton
    @ViewBuilder let secondary: () -> Secondary
    @ViewBuilder let footer: () -> Footer
    let onGoogleSignIn: @MainActor () -> Void

    var body: some View {
        VStack(spacing: AppSpacing.three) {
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(AppColor.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(AppSpacing.three)
                    .background(AppColor.dangerSoft, in: RoundedRectangle(cornerRadius: AppRadius.field))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("\(identifierPrefix).error")
                    .accessibilityAddTraits(.updatesFrequently)
            }

            appleButton()
                .disabled(isBusy)
                .accessibilityValue(loadingProvider == .apple ? loadingLabel : "")
                .overlay {
                    if loadingProvider == .apple {
                        ProgressView()
                            .padding(AppSpacing.two)
                            .background(AppColor.surface, in: Circle())
                            .accessibilityHidden(true)
                            .allowsHitTesting(false)
                    }
                }

            AuthButton.google(
                title: googleTitle,
                loadingLabel: loadingLabel,
                isLoading: loadingProvider == .google,
                isDisabled: isBusy,
                action: onGoogleSignIn
            )
            .accessibilityIdentifier("\(identifierPrefix).google")

            secondary()
            footer()
                .font(.caption)
                .foregroundStyle(AppColor.textTertiary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, AppSpacing.three)
        }
    }

    private var isBusy: Bool { loadingProvider != nil || isDisabled }
}

struct SecondaryAuthButton: View {
    let title: String
    var isDisabled = false
    let action: @MainActor () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: AppLayout.minimumTouchTarget)
                .padding(.horizontal, AppSpacing.four)
        }
        .buttonStyle(ScaleButtonStyle())
        .foregroundStyle(AppColor.accent)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.6 : 1)
    }
}
