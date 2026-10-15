import SwiftUI
import UIKit

/// Sits below `AppOverlayWindow`, so a menu opened through the hole, a dialog or a toast still
/// shows above the tour.
@MainActor
final class ProductTourWindow: UIWindow {
    private static var installed: ProductTourWindow?

    private let regions: ProductTourHitRegions

    static func install<Root: View>(in scene: UIWindowScene, regions: ProductTourHitRegions = .shared, root: () -> Root) {
        guard installed?.windowScene !== scene else { return }
        let window = ProductTourWindow(windowScene: scene, regions: regions)
        window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.normal.rawValue + 0.5)
        window.backgroundColor = .clear
        let host = UIHostingController(rootView: root())
        host.view.backgroundColor = .clear
        window.rootViewController = host
        // Never key: the tour has no text input and must not take the keyboard from the app.
        window.isHidden = false
        installed = window
    }

    static func setInterfaceStyle(_ style: UIUserInterfaceStyle) {
        installed?.overrideUserInterfaceStyle = style
    }

    private init(windowScene: UIWindowScene, regions: ProductTourHitRegions) {
        self.regions = regions
        super.init(windowScene: windowScene)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard regions.capturesTouch(at: point) else { return nil }
        return super.hitTest(point, with: event) ?? rootViewController?.view
    }
}

struct ProductTourInstaller<Root: View>: UIViewRepresentable {
    let interfaceStyle: UIUserInterfaceStyle
    var regions: ProductTourHitRegions = .shared
    @ViewBuilder let root: () -> Root

    func makeUIView(context: Context) -> InstallerView {
        let view = InstallerView()
        view.install = { scene in
            ProductTourWindow.install(in: scene, regions: regions, root: root)
        }
        return view
    }

    func updateUIView(_ view: InstallerView, context: Context) {
        view.interfaceStyle = interfaceStyle
        ProductTourWindow.setInterfaceStyle(interfaceStyle)
    }

    final class InstallerView: UIView {
        var interfaceStyle: UIUserInterfaceStyle = .unspecified
        var install: ((UIWindowScene) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let scene = window?.windowScene else { return }
            install?(scene)
            ProductTourWindow.setInterfaceStyle(interfaceStyle)
        }
    }
}
