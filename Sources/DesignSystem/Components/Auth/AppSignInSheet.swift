import SwiftUI

/// Content for the host's single `appBottomSheet` presenter. The whole sheet scrolls, including
/// its heading, so long copy and accessibility text never trap the provider or close actions.
struct AppSignInSheet<AppleButton: View, Footer: View>: View {
    let title: String
    let subtitle: String
    let googleTitle: String
    let closeTitle: String
    let loadingLabel: String
    var errorMessage: String?
    var loadingProvider: AuthLoadingProvider?
    var isDisabled = false
    var identifierPrefix = "auth"
    @ViewBuilder let appleButton: () -> AppleButton
    @ViewBuilder let footer: () -> Footer
    let onGoogleSignIn: @MainActor () -> Void
    let onClose: @MainActor () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.four) {
                VStack(alignment: .leading, spacing: AppSpacing.two) {
                    Text(title)
                        .appText(AppType.title, size: 22, weight: .bold, lineHeight: 28)
                        .foregroundStyle(AppColor.text)
                        .accessibilityAddTraits(.isHeader)
                    Text(subtitle)
                        .appText(AppType.body, size: 15, lineHeight: 21)
                        .foregroundStyle(AppColor.textTertiary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)

                AuthSurface(
                    googleTitle: googleTitle,
                    loadingLabel: loadingLabel,
                    errorMessage: errorMessage,
                    loadingProvider: loadingProvider,
                    isDisabled: isDisabled,
                    identifierPrefix: identifierPrefix,
                    appleButton: appleButton
                ) {
                    SecondaryAuthButton(
                        title: closeTitle,
                        isDisabled: isDisabled || loadingProvider != nil,
                        action: onClose
                    )
                    .accessibilityIdentifier("\(identifierPrefix).close")
                } footer: {
                    footer()
                } onGoogleSignIn: {
                    onGoogleSignIn()
                }
            }
            .frame(maxWidth: AppLayout.maximumContentWidth, alignment: .leading)
            .padding(.horizontal, AppSpacing.four)
            // Own the grab-handle clearance once; the host must not wrap this in a titled scaffold.
            .padding(.top, 30)
            .padding(.bottom, AppSpacing.seven)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
    }
}
