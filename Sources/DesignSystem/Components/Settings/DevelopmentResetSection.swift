#if DEBUG
import SwiftUI

/// The Debug-only "Developer → Reset install" group an app puts at the end of its Profile page
/// (`DevelopmentReset`). It asks with the app-owned confirmation dialog, never a system alert.
/// Its copy is fixed English developer text: the row never reaches a user, so it has no
/// translation keys. Only the cancel title comes from the caller (the app's shared "Cancel").
///
/// UI tests find the row as `profile.developer.reset-install` and confirm with `dialog.confirm`.
struct DevelopmentResetSection: View {
    let isGuest: Bool
    let isResetting: Bool
    let cancelTitle: String
    let onReset: @MainActor () async -> Void

    @State private var isConfirming = false

    var body: some View {
        SettingsGroup(title: "Developer") {
            SettingsRow(
                title: isResetting ? "Resetting install…" : "Reset install",
                subtitle: "Deletes the guest, the session and all local data; the app restarts as a fresh install.",
                icon: "hammer",
                accessibilityIdentifier: "profile.developer.reset-install"
            ) {
                guard !isResetting else { return }
                isConfirming = true
            }
        }
        .appConfirmationDialog(
            isPresented: $isConfirming,
            title: "Reset install?",
            message: isGuest
                ? "The guest is deleted on the server, every local key and the install ID are wiped, and the app restarts as a fresh install."
                : "You are signed out, every local key and the install ID are wiped, and the app restarts as a fresh install.",
            cancelTitle: cancelTitle,
            confirmTitle: "Reset",
            isDestructive: true,
            isLoading: isResetting
        ) {
            guard !isResetting else { return }
            Task {
                await onReset()
                isConfirming = false
            }
        }
    }
}
#endif
