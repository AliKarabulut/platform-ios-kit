import SwiftUI
import UIKit

/// Keeps a view's pixels out of screenshots, screen recordings and mirroring.
///
/// iOS has no API for this. The view is drawn inside the canvas of a secure-entry `UITextField`,
/// the layer the system leaves out of every capture (it is what hides a typed password): the
/// person reading sees the view, a screenshot shows its space empty. That canvas is a UIKit
/// internal. When it cannot be found the view is drawn normally and is hidden instead while the
/// scene is recorded or mirrored, the capture signal Apple documents.
enum CaptureProtection {
    /// Off for runs whose captures are the point: App Store previews and UI-test screenshots.
    /// Set once at launch, before the first protected view appears.
    @MainActor static var isEnabled = true
}

extension View {
    /// Draws the view out of reach of screen captures. The view fills the space it is offered,
    /// as the scroll view it usually wraps does.
    @MainActor @ViewBuilder func captureProtected() -> some View {
        if CaptureProtection.isEnabled {
            CaptureShield(content: self)
        } else {
            self
        }
    }
}

private struct CaptureShield<Content: View>: UIViewControllerRepresentable {
    let content: Content

    func makeUIViewController(context: Context) -> CaptureShieldController {
        CaptureShieldController(rootView: root(context))
    }

    func updateUIViewController(_ controller: CaptureShieldController, context: Context) {
        controller.rootView = root(context)
    }

    /// A hosting controller starts from a fresh environment; the content keeps the one it was
    /// placed in (the reader's palette, layout direction and controllers).
    private func root(_ context: Context) -> AnyView {
        AnyView(content.environment(\.self, context.environment))
    }
}

final class CaptureShieldController: UIViewController {
    private let hosting: UIHostingController<AnyView>
    /// Owns the secure canvas the content is drawn in; never on screen itself.
    private let secureField = UITextField()
    private let canvas: UIView?

    var rootView: AnyView {
        get { hosting.rootView }
        set { hosting.rootView = newValue }
    }

    /// Whether the content sits in the secure canvas, out of every capture.
    var isProtecting: Bool { canvas != nil }
    var isContentHidden: Bool { hosting.view.isHidden }

    init(rootView: AnyView, findsCanvas: Bool = true) {
        hosting = UIHostingController(rootView: rootView)
        canvas = findsCanvas ? Self.secureCanvas(of: secureField) : nil
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func loadView() {
        view = UIView()
        view.backgroundColor = .clear
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        hosting.view.backgroundColor = .clear
        // The screen around the shield already answers the keyboard; a second answer from inside
        // would lift the content twice.
        hosting.safeAreaRegions = .container
        addChild(hosting)
        if let canvas {
            canvas.isUserInteractionEnabled = true
            view.addSubview(canvas)
            canvas.addSubview(hosting.view)
        } else {
            view.addSubview(hosting.view)
            observeCapture()
        }
        hosting.didMove(toParent: self)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        canvas?.frame = view.bounds
        hosting.view.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        if canvas == nil { captureChanged() }
    }

    /// The fallback: hide the content while the scene is recorded, mirrored or remotely viewed.
    func setCaptured(_ captured: Bool) {
        hosting.view.isHidden = captured
    }

    private func observeCapture() {
        if #available(iOS 17.0, *) {
            registerForTraitChanges([UITraitSceneCaptureState.self]) { (controller: CaptureShieldController, _: UITraitCollection) in
                controller.captureChanged()
            }
        } else {
            NotificationCenter.default.addObserver(
                self,
                selector: #selector(captureChanged),
                name: UIScreen.capturedDidChangeNotification,
                object: nil
            )
        }
    }

    @objc private func captureChanged() {
        if #available(iOS 17.0, *) {
            setCaptured(traitCollection.sceneCaptureState == .active)
        } else {
            setCaptured(view.window?.windowScene?.screen.isCaptured ?? false)
        }
    }

    /// The view a secure-entry field draws its text in (`_UITextLayoutCanvasView` since iOS 15).
    /// Found by name so a rename in a later iOS falls back instead of embedding the wrong view.
    private static func secureCanvas(of field: UITextField) -> UIView? {
        field.isSecureTextEntry = true
        return field.subviews.first { String(describing: type(of: $0)).contains("CanvasView") }
    }
}
