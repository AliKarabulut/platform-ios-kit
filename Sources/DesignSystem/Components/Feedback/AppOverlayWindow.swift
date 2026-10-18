import SwiftUI
import UIKit

@MainActor
final class AppOverlayWindow: UIWindow {
    private static var installed: AppOverlayWindow?

    static func install(in scene: UIWindowScene) {
        guard installed?.windowScene !== scene else { return }
        let window = AppOverlayWindow(windowScene: scene)
        window.windowLevel = .normal + 1
        window.backgroundColor = .clear
        let host = UIHostingController(rootView: AppOverlayRoot())
        host.view.backgroundColor = .clear
        window.rootViewController = host
        // Never key: the layer has no text input and must not take the keyboard from the app.
        window.isHidden = false
        installed = window
    }

    static func setInterfaceStyle(_ style: UIUserInterfaceStyle) {
        installed?.overrideUserInterfaceStyle = style
    }

    static var toastFrame: CGRect?
    /// A replaced toast's card disappears after the new one appeared, and must not clear the new
    /// card's frame (touches would fall through to the app).
    static var toastFrameID: Int?

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        // SwiftUI draws the layer inside the hosting view without subviews, so the layer decides
        // itself which touches it takes.
        let capturesAll = DropdownMenuCenter.shared.menu != nil
            || DialogCenter.shared.dialog != nil
            || SpotlightHintCenter.shared.hint != nil
        if capturesAll { return super.hitTest(point, with: event) }
        if let frame = Self.toastFrame, ToastCenter.shared.active != nil, frame.contains(point) {
            return super.hitTest(point, with: event)
        }
        return nil
    }
}

@MainActor
enum AppOverlayStrings {
    static var close = "Close"
}

/// The separate window cannot inherit the layout direction or the locale from the app's root view.
@MainActor
final class AppOverlaySettings: ObservableObject {
    static let shared = AppOverlaySettings()
    @Published var layoutDirection: LayoutDirection = .leftToRight
    /// Dates and numbers in a toast or dialog follow the app's language, as the root's do.
    @Published var locale: Locale = .current
    private init() {}
}

struct AppOverlayInstaller: UIViewRepresentable {
    let interfaceStyle: UIUserInterfaceStyle
    let layoutDirection: LayoutDirection
    let closeLabel: String
    /// Read from the root's environment, where the app sets its interface language.
    @Environment(\.locale) private var locale

    func makeUIView(context: Context) -> InstallerView { InstallerView() }

    func updateUIView(_ view: InstallerView, context: Context) {
        AppOverlayStrings.close = closeLabel
        if AppOverlaySettings.shared.layoutDirection != layoutDirection {
            AppOverlaySettings.shared.layoutDirection = layoutDirection
        }
        if AppOverlaySettings.shared.locale != locale {
            AppOverlaySettings.shared.locale = locale
        }
        view.interfaceStyle = interfaceStyle
        AppOverlayWindow.setInterfaceStyle(interfaceStyle)
    }

    final class InstallerView: UIView {
        var interfaceStyle: UIUserInterfaceStyle = .unspecified

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let scene = window?.windowScene else { return }
            AppOverlayWindow.install(in: scene)
            AppOverlayWindow.setInterfaceStyle(interfaceStyle)
        }
    }
}

private struct AppOverlayRoot: View {
    @ObservedObject private var toasts = ToastCenter.shared
    @ObservedObject private var dialogs = DialogCenter.shared
    @ObservedObject private var menus = DropdownMenuCenter.shared
    @ObservedObject private var spotlightHints = SpotlightHintCenter.shared
    @ObservedObject private var settings = AppOverlaySettings.shared

    var body: some View {
        GeometryReader { proxy in
            let insets = proxy.safeAreaInsets
            let size = CGSize(
                width: proxy.size.width + insets.leading + insets.trailing,
                height: proxy.size.height + insets.top + insets.bottom
            )
            ZStack(alignment: .top) {
                if let hint = spotlightHints.hint {
                    SpotlightHintLayer(hint: hint, size: size, safeArea: insets)
                }
                if let menu = menus.menu {
                    DropdownMenuLayer(menu: menu, safeArea: insets, size: size)
                }
                if let dialog = dialogs.dialog {
                    ConfirmationDialogLayer(dialog: dialog)
                }
                ToastLayer(center: toasts, topInset: insets.top)
            }
            .frame(width: size.width, height: size.height)
            .ignoresSafeArea()
        }
        .environment(\.layoutDirection, settings.layoutDirection)
        .environment(\.locale, settings.locale)
    }
}
