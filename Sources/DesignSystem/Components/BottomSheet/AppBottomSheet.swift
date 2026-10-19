import FloatingPanel
import SwiftUI
import UIKit

enum AppBottomSheetDetent: Hashable {
    case medium
    case large
    case fraction(CGFloat)
    case height(CGFloat)

    var presentationDetent: PresentationDetent {
        switch self {
        case .medium:
            return .medium
        case .large:
            return .large
        case let .fraction(value):
            return .fraction(min(max(value, 0.1), 0.9))
        case let .height(value):
            return .height(max(value, 1))
        }
    }
}

enum AppBottomSheetContentInteraction: Equatable {
    case resizes
    case scrolls

    var presentationContentInteraction: PresentationContentInteraction {
        switch self {
        case .resizes:
            return .resizes
        case .scrolls:
            return .scrolls
        }
    }
}

struct AppBottomSheetConfiguration: Equatable {
    static let maximumHeightRatio: CGFloat = 0.9

    let detents: Set<AppBottomSheetDetent>
    let initialDetent: AppBottomSheetDetent
    let showsDragIndicator: Bool
    let allowsInteractiveDismissal: Bool
    let contentInteraction: AppBottomSheetContentInteraction
    let cornerRadius: CGFloat

    init(
        detents: Set<AppBottomSheetDetent> = [.medium],
        initialDetent: AppBottomSheetDetent? = nil,
        showsDragIndicator: Bool = true,
        allowsInteractiveDismissal: Bool = true,
        contentInteraction: AppBottomSheetContentInteraction = .resizes,
        cornerRadius: CGFloat = 20
    ) {
        let resolvedDetents = detents.isEmpty ? Set([AppBottomSheetDetent.medium]) : detents
        self.detents = resolvedDetents

        if let initialDetent, resolvedDetents.contains(initialDetent) {
            self.initialDetent = initialDetent
        } else if resolvedDetents.contains(.medium) {
            self.initialDetent = .medium
        } else {
            self.initialDetent = resolvedDetents.sorted(by: Self.sortDetents).first ?? .medium
        }

        self.showsDragIndicator = showsDragIndicator
        self.allowsInteractiveDismissal = allowsInteractiveDismissal
        self.contentInteraction = contentInteraction
        self.cornerRadius = max(cornerRadius, 0)
    }

    private static func sortDetents(
        _ left: AppBottomSheetDetent,
        _ right: AppBottomSheetDetent
    ) -> Bool {
        left.sortOrder < right.sortOrder
    }
}

/// Drawn by `appBottomSheet(title:subtitle:)`, never by the sheet's content itself.
private struct AppBottomSheetScaffold<Content: View>: View {
    let title: String
    let subtitle: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: AppSpacing.two) {
                Text(title)
                    .appText(AppType.title, size: 22, weight: .bold, lineHeight: 28)
                    .foregroundStyle(AppColor.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)

                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .appText(AppType.body, size: 15, lineHeight: 21)
                        .foregroundStyle(AppColor.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, AppSpacing.four)
            // Clear of the grab handle (10pt padding + the handle itself).
            .padding(.top, 30)
            .padding(.bottom, AppSpacing.four)

            content()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

private extension AppBottomSheetDetent {
    var sortOrder: CGFloat {
        switch self {
        case let .height(value):
            return max(value, 1)
        case let .fraction(value):
            return min(max(value, 0.1), 0.9) * 1_000
        case .medium:
            return 500
        case .large:
            return 1_000
        }
    }
}

extension View {
    /// - Parameters:
    ///   - onDismiss: called as the sheet starts to hide.
    ///   - onDismissed: called once the hide animation has finished, for work that must not run
    ///     under the moving sheet (pushing the next page after a sheet's "continue").
    func appBottomSheet<SheetContent: View>(
        isPresented: Binding<Bool>,
        id: String,
        title: String? = nil,
        subtitle: String? = nil,
        keepsContentMounted: Bool = false,
        coordinator: BottomSheetCoordinator? = nil,
        configuration: AppBottomSheetConfiguration = AppBottomSheetConfiguration(),
        onDismiss: (() -> Void)? = nil,
        onDismissed: (() -> Void)? = nil,
        @ViewBuilder content: @escaping () -> SheetContent
    ) -> some View {
        modifier(
            AppBottomSheetModifier(
                isPresented: isPresented,
                id: id,
                title: title,
                subtitle: subtitle,
                keepsContentMounted: keepsContentMounted,
                coordinator: coordinator ?? .shared,
                configuration: configuration,
                onDismiss: onDismiss,
                onDismissed: onDismissed,
                sheetContent: content
            )
        )
    }
}

private struct AppBottomSheetModifier<SheetContent: View>: ViewModifier {
    @Binding var isPresented: Bool
    let id: String
    let title: String?
    let subtitle: String?
    let keepsContentMounted: Bool
    let coordinator: BottomSheetCoordinator?
    let configuration: AppBottomSheetConfiguration
    let onDismiss: (() -> Void)?
    let onDismissed: (() -> Void)?
    @ViewBuilder let sheetContent: () -> SheetContent
    @State private var panelState: FloatingPanelState? = .hidden
    @State private var hasPresented = false
    /// A hidden sheet (several sit on every tab) must not re-render its content on each update of
    /// its host.
    @State private var isContentMounted = false
    /// The panel compares its layout by identity and re-lays the surface out for a new object, so
    /// the layout and the appearance are made once per configuration, not on every update.
    @State private var panelObjects = PanelObjects()
    /// How long the presentation spring below takes to come to rest.
    private static var presentationSettle: Duration { .milliseconds(450) }
    /// One frame and a little: long enough for freshly mounted content to lay out and report its
    /// size before the panel starts to move.
    private static var contentLayout: Duration { .milliseconds(34) }
    /// How long the hide below takes to come to rest: the 0.24 s ease-out, or FloatingPanel's
    /// default spring (response 0.25) on iOS 17 and earlier.
    private static var dismissalSettle: Duration { .milliseconds(300) }
    /// When hidden content is unmounted, counted from the start of the hide.
    private static var contentUnmount: Duration { .milliseconds(400) }

    func body(content: Content) -> some View {
        // The panel hangs on an empty layer over the view it modifies, never on the view itself:
        // FloatingPanel hosts the view it modifies in a controller of its own, where a page stopped
        // re-rendering on iPad and its hidden navigation bar never reached the stack (an empty
        // system bar pushed the page down). The layer takes touches only while a sheet is up.
        content
            .overlay { panelLayer }
            .onAppear { synchronizePresentation(isPresented) }
            .onDisappear {
                // A page popped with its sheet still up: nothing will hide it, so stop holding the
                // registry (a paywall would otherwise wait for it).
                guard hasPresented else { return }
                coordinator?.unregister(id: id)
            }
            .onChange(of: isPresented) { synchronizePresentation($0) }
            .onChange(of: panelState) { state in
                guard state == .tip, isPresented else { return }
                isPresented = false
            }
    }

    private var panelLayer: some View {
        Color.clear
            .floatingPanel(coordinator: AppFloatingPanelCoordinator.self, onEvent: handleEvent) { _ in
                panelContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AppColor.surface)
                    // `sheet.<id>` while presented: UI tests wait for a sheet to open and close.
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier(hasPresented ? "sheet.\(id)" : "")
                    .accessibilityAction(.escape) {
                        guard configuration.allowsInteractiveDismissal else { return }
                        isPresented = false
                    }
            }
            .floatingPanelState($panelState)
            .floatingPanelLayout(panelObjects.layout(for: configuration))
            .floatingPanelSurfaceAppearance(panelObjects.appearance(cornerRadius: configuration.cornerRadius))
            .floatingPanelGrabberHandlePadding(10)
            .environment(\.appBottomSheetConfiguration, configuration)
            // The layer's controller takes every touch; with no sheet up they belong to the page.
            .allowsHitTesting(hasPresented)
    }

    @ViewBuilder private var panelContent: some View {
        if !isContentMounted && !keepsContentMounted {
            Color.clear
        } else if let title {
            AppBottomSheetScaffold(title: title, subtitle: subtitle, content: sheetContent)
        } else {
            sheetContent()
        }
    }

    private func synchronizePresentation(_ presented: Bool) {
        if presented {
            guard !hasPresented else { return }
            hasPresented = true
            let wasMounted = isContentMounted || keepsContentMounted
            isContentMounted = true
            coordinator?.register(id: id) { isPresented = false }
            Task { @MainActor in
                // Content sized sheets report their height from the first layout of the content:
                // it is laid out in the hidden panel first, so the spring starts towards the
                // height of this content, not the last one shown.
                if !wasMounted { try? await Task.sleep(for: Self.contentLayout) }
                guard hasPresented else { return }
                withAnimation(.spring(response: 0.32, dampingFraction: 1)) {
                    panelState = panelObjects.layout(for: configuration).initialState
                }
                // Settled only once the spring has come to rest: the app tour measures a view
                // inside a sheet only then.
                try? await Task.sleep(for: Self.presentationSettle)
                guard hasPresented else { return }
                coordinator?.setMotion(.settled, for: id)
            }
        } else {
            guard hasPresented else { return }
            hasPresented = false
            withAnimation(.easeOut(duration: 0.24)) { panelState = .hidden }
            coordinator?.unregister(id: id)
            onDismiss?()
            let onDismissed = onDismissed
            Task { @MainActor in
                try? await Task.sleep(for: Self.dismissalSettle)
                // Reported even if the sheet was shown again meanwhile: the host decides whether
                // its waiting work still applies.
                onDismissed?()
                try? await Task.sleep(for: Self.contentUnmount - Self.dismissalSettle)
                if !hasPresented { isContentMounted = false }
            }
        }
    }

    private func handleEvent(_ event: AppFloatingPanelCoordinator.Event) {
        switch event {
        case .backdropTapped:
            guard configuration.allowsInteractiveDismissal else { return }
            isPresented = false
        case .willBeginDragging:
            coordinator?.setMotion(.moving, for: id)
        case .didEndDragging:
            coordinator?.setMotion(.settled, for: id)
        }
    }
}

@MainActor
private final class PanelObjects {
    private var layoutConfiguration: AppBottomSheetConfiguration?
    private var cachedLayout: AppFloatingPanelLayout?
    private var appearanceRadius: CGFloat?
    private var cachedAppearance: SurfaceAppearance?

    func layout(for configuration: AppBottomSheetConfiguration) -> AppFloatingPanelLayout {
        if let cachedLayout, layoutConfiguration == configuration { return cachedLayout }
        let layout = AppFloatingPanelLayout(configuration: configuration)
        cachedLayout = layout
        layoutConfiguration = configuration
        return layout
    }

    func appearance(cornerRadius: CGFloat) -> SurfaceAppearance {
        if let cachedAppearance, appearanceRadius == cornerRadius { return cachedAppearance }
        let appearance = SurfaceAppearance()
        // Same token the content paints (`panelContent`), so the strip below a short sheet's
        // content isn't a second, lighter grey in dark mode.
        appearance.backgroundColor = UIColor(AppColor.surface)
        appearance.cornerRadius = cornerRadius
        appearance.cornerCurve = .continuous
        appearance.shadows = [.init()]
        cachedAppearance = appearance
        appearanceRadius = cornerRadius
        return appearance
    }
}

private final class AppFloatingPanelLayout: NSObject, FloatingPanelLayout {
    let position: FloatingPanelPosition = .bottom
    let initialState: FloatingPanelState
    let anchors: [FloatingPanelState: FloatingPanelLayoutAnchoring]

    init(configuration: AppBottomSheetConfiguration) {
        let visible = configuration.detents.sorted { $0.sortOrder < $1.sortOrder }
        let lower = visible.first ?? .medium
        let upper = visible.count > 1 ? visible.last : nil
        initialState = upper == configuration.initialDetent ? .full : .half
        var anchors: [FloatingPanelState: FloatingPanelLayoutAnchoring] = [
            .half: Self.anchor(for: lower)
        ]
        if let upper { anchors[.full] = Self.anchor(for: upper) }
        if configuration.allowsInteractiveDismissal {
            anchors[.tip] = FloatingPanelLayoutAnchor(
                absoluteInset: 0,
                edge: .bottom,
                referenceGuide: .superview
            )
        }
        self.anchors = anchors
    }

    func prepareLayout(surfaceView: UIView, in view: UIView) -> [NSLayoutConstraint] {
        return [
            surfaceView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            surfaceView.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ]
    }

    func backdropAlpha(for state: FloatingPanelState) -> CGFloat {
        state == .hidden || state == .tip ? 0 : 0.45
    }

    private static func anchor(for detent: AppBottomSheetDetent) -> FloatingPanelLayoutAnchoring {
        switch detent {
        case .medium:
            return FloatingPanelLayoutAnchor(fractionalInset: 0.5, edge: .bottom, referenceGuide: .superview)
        case .large:
            return FloatingPanelLayoutAnchor(absoluteInset: 0, edge: .top, referenceGuide: .safeArea)
        case let .fraction(value):
            return FloatingPanelLayoutAnchor(
                fractionalInset: min(max(value, 0.1), 0.9),
                edge: .bottom,
                referenceGuide: .superview
            )
        case let .height(value):
            return FloatingPanelLayoutAnchor(
                absoluteInset: max(value, 1),
                edge: .bottom,
                referenceGuide: .superview
            )
        }
    }
}

private struct AppBottomSheetConfigurationKey: EnvironmentKey {
    static let defaultValue = AppBottomSheetConfiguration()
}

private extension EnvironmentValues {
    var appBottomSheetConfiguration: AppBottomSheetConfiguration {
        get { self[AppBottomSheetConfigurationKey.self] }
        set { self[AppBottomSheetConfigurationKey.self] = newValue }
    }
}

@MainActor
private final class AppFloatingPanelCoordinator: NSObject, FloatingPanelCoordinator, FloatingPanelControllerDelegate {
    enum Event {
        case backdropTapped
        case willBeginDragging
        case didEndDragging
    }

    let proxy: FloatingPanelProxy
    private let action: (Event) -> Void
    private lazy var backdropTap = UITapGestureRecognizer(target: self, action: #selector(didTapBackdrop))
    private var allowsPanelDragging = true

    init(action: @escaping (Event) -> Void) {
        self.action = action
        proxy = FloatingPanelProxy(controller: FloatingPanelController())
        super.init()
    }

    func setupFloatingPanel<Main: View, Content: View>(
        mainHostingController: UIHostingController<Main>,
        contentHostingController: UIHostingController<Content>
    ) {
        contentHostingController.view.backgroundColor = .clear
        controller.set(contentViewController: contentHostingController)
        controller.delegate = self
        controller.backdropView.addGestureRecognizer(backdropTap)
        controller.addPanel(toParent: mainHostingController, animated: false)
    }

    func onUpdate<Representable>(
        context: UIViewControllerRepresentableContext<Representable>
    ) where Representable: UIViewControllerRepresentable {
        let configuration = context.environment.appBottomSheetConfiguration
        backdropTap.isEnabled = configuration.allowsInteractiveDismissal
        controller.isRemovalInteractionEnabled = configuration.allowsInteractiveDismissal
        allowsPanelDragging = configuration.allowsInteractiveDismissal || configuration.detents.count > 1
        controller.surfaceView.grabberHandle.isHidden = !configuration.showsDragIndicator
        controller.surfaceView.grabberHandleSize = CGSize(width: 44, height: 5)
    }

    func floatingPanelWillBeginDragging(_ fpc: FloatingPanelController) {
        action(.willBeginDragging)
    }

    func floatingPanelShouldBeginDragging(_ fpc: FloatingPanelController) -> Bool {
        allowsPanelDragging
    }

    func floatingPanelDidEndAttracting(_ fpc: FloatingPanelController) {
        action(.didEndDragging)
    }

    @objc private func didTapBackdrop() {
        action(.backdropTapped)
    }
}
