import SwiftUI

@MainActor
final class DialogCenter: ObservableObject {
    static let shared = DialogCenter()

    struct Dialog: Identifiable {
        let id: UUID
        let title: String
        let message: String
        let cancelTitle: String
        let confirmTitle: String
        let isDestructive: Bool
        let isLoading: Bool
        let isConfirmDisabled: Bool
        let allowsBackdropDismiss: Bool
        let onCancel: @MainActor () -> Void
        let onConfirm: @MainActor () -> Void
    }

    @Published private(set) var dialog: Dialog?

    private init() {}

    func present(_ dialog: Dialog) {
        withAnimation(.easeOut(duration: 0.2)) { self.dialog = dialog }
    }

    func update(_ dialog: Dialog) {
        guard self.dialog?.id == dialog.id else { return }
        self.dialog = dialog
    }

    func dismiss(id: UUID) {
        guard dialog?.id == id else { return }
        withAnimation(.easeIn(duration: 0.16)) { dialog = nil }
    }
}

extension View {
    func appConfirmationDialog(
        isPresented: Binding<Bool>,
        title: String,
        message: String,
        cancelTitle: String,
        confirmTitle: String,
        isDestructive: Bool = false,
        isLoading: Bool = false,
        isConfirmDisabled: Bool = false,
        allowsBackdropDismiss: Bool = true,
        onCancel: @escaping @MainActor () -> Void = {},
        onConfirm: @escaping @MainActor () -> Void
    ) -> some View {
        modifier(ConfirmationDialogModifier(
            isPresented: isPresented,
            dialogContent: .init(
                title: title, message: message, cancelTitle: cancelTitle, confirmTitle: confirmTitle,
                isDestructive: isDestructive, isLoading: isLoading, isConfirmDisabled: isConfirmDisabled,
                allowsBackdropDismiss: allowsBackdropDismiss
            ),
            onCancel: onCancel,
            onConfirm: onConfirm
        ))
    }
}

private struct ConfirmationDialogModifier: ViewModifier {
    struct DialogContent: Equatable {
        let title: String
        let message: String
        let cancelTitle: String
        let confirmTitle: String
        let isDestructive: Bool
        let isLoading: Bool
        let isConfirmDisabled: Bool
        let allowsBackdropDismiss: Bool
    }

    @Binding var isPresented: Bool
    let dialogContent: DialogContent
    let onCancel: @MainActor () -> Void
    let onConfirm: @MainActor () -> Void

    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { sync() }
            .onChange(of: isPresented) { _ in sync() }
            .onChange(of: dialogContent) { _ in
                if isPresented { DialogCenter.shared.update(dialog) }
            }
            .onDisappear { DialogCenter.shared.dismiss(id: id) }
    }

    private func sync() {
        if isPresented {
            DialogCenter.shared.present(dialog)
        } else {
            DialogCenter.shared.dismiss(id: id)
        }
    }

    private var dialog: DialogCenter.Dialog {
        let binding = $isPresented
        return DialogCenter.Dialog(
            id: id,
            title: dialogContent.title,
            message: dialogContent.message,
            cancelTitle: dialogContent.cancelTitle,
            confirmTitle: dialogContent.confirmTitle,
            isDestructive: dialogContent.isDestructive,
            isLoading: dialogContent.isLoading,
            isConfirmDisabled: dialogContent.isConfirmDisabled,
            allowsBackdropDismiss: dialogContent.allowsBackdropDismiss,
            onCancel: {
                onCancel()
                binding.wrappedValue = false
            },
            onConfirm: onConfirm
        )
    }
}

struct ConfirmationDialogLayer: View {
    let dialog: DialogCenter.Dialog

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            Color.black.opacity(0.38)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    if dialog.allowsBackdropDismiss, !dialog.isLoading { dialog.onCancel() }
                }
                .accessibilityLabel(dialog.cancelTitle)
                .accessibilityAddTraits(.isButton)
                .accessibilityHidden(!dialog.allowsBackdropDismiss)

            VStack(spacing: 0) {
                Text(dialog.title)
                    .appText(AppType.sectionTitle)
                    .foregroundStyle(AppColor.text)
                    .multilineTextAlignment(.center)
                Text(dialog.message)
                    .appText(AppType.subhead, weight: .regular, lineHeight: 21)
                    .foregroundStyle(AppColor.textTertiary)
                    .multilineTextAlignment(.center)
                    .padding(.top, AppSpacing.three)
                HStack(spacing: AppSpacing.three) {
                    PrimaryButton(
                        title: dialog.cancelTitle,
                        variant: .secondary,
                        isDisabled: dialog.isLoading,
                        action: dialog.onCancel
                    )
                    .accessibilityIdentifier("dialog.cancel")
                    PrimaryButton(
                        title: dialog.confirmTitle,
                        variant: dialog.isDestructive ? .danger : .primary,
                        isLoading: dialog.isLoading,
                        isDisabled: dialog.isConfirmDisabled,
                        action: dialog.onConfirm
                    )
                    .accessibilityIdentifier("dialog.confirm")
                }
                .padding(.top, AppSpacing.five)
            }
            .padding(AppSpacing.five)
            .frame(maxWidth: 360)
            .background(AppColor.surfaceRaised, in: RoundedRectangle(cornerRadius: AppRadius.modal))
            .overlay {
                RoundedRectangle(cornerRadius: AppRadius.modal)
                    .stroke(AppColor.separator, lineWidth: 1 / UIScreen.main.scale)
            }
            .shadow(color: .black.opacity(colorScheme == .dark ? 0.45 : 0.2), radius: 24, y: 12)
            .padding(AppSpacing.five)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.isModal)
            .accessibilityIdentifier("dialog.root")
        }
        .transition(.opacity)
    }
}
