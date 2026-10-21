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
    let fitsContent: Bool
    let maximumContentHeightRatio: CGFloat

    init(
        detents: Set<AppBottomSheetDetent> = [.medium],
        initialDetent: AppBottomSheetDetent? = nil,
        showsDragIndicator: Bool = true,
        allowsInteractiveDismissal: Bool = true,
        contentInteraction: AppBottomSheetContentInteraction = .resizes,
        cornerRadius: CGFloat = 20,
        fitsContent: Bool = false,
        maximumContentHeightRatio: CGFloat = AppBottomSheetConfiguration.maximumHeightRatio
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
        self.fitsContent = fitsContent
        self.maximumContentHeightRatio = maximumContentHeightRatio.isFinite
            ? min(max(maximumContentHeightRatio, 0.1), Self.maximumHeightRatio)
            : Self.maximumHeightRatio
    }

    /// Content includes its own padding and, when supplied, the presenter's title scaffold.
    /// Safe-area clearance belongs to the panel, so it is counted exactly once here.
    func fitting(
        contentHeight: CGFloat, containerHeight: CGFloat,
        safeAreaTop: CGFloat, safeAreaBottom: CGFloat
    ) -> Self {
        guard fitsContent, contentHeight.isFinite, contentHeight > 0,
              containerHeight.isFinite, containerHeight > 0 else { return self }
        let limit = max(1, min(containerHeight * maximumContentHeightRatio, containerHeight - safeAreaTop))
        let detent = AppBottomSheetDetent.height(min(ceil(contentHeight + safeAreaBottom), limit))
        return Self(
            detents: [detent], initialDetent: detent,
            showsDragIndicator: showsDragIndicator,
            allowsInteractiveDismissal: allowsInteractiveDismissal,
            contentInteraction: contentInteraction, cornerRadius: cornerRadius,
            fitsContent: true, maximumContentHeightRatio: maximumContentHeightRatio
        )
    }

    private static func sortDetents(
        _ left: AppBottomSheetDetent,
        _ right: AppBottomSheetDetent
    ) -> Bool {
        left.sortOrder < right.sortOrder
    }
}

private struct AppBottomSheetContentMeasurement: Equatable {
    var generation = 0
    var bodyHeight: CGFloat?
    var headerHeight: CGFloat = 0
}

private struct AppBottomSheetContentHeightKey: PreferenceKey {
    static let defaultValue = AppBottomSheetContentMeasurement()

    static func reduce(
        value: inout AppBottomSheetContentMeasurement,
        nextValue: () -> AppBottomSheetContentMeasurement
    ) {
        let next = nextValue()
        guard next.bodyHeight != nil || next.headerHeight > 0 else { return }
        value.generation = next.generation
        if let height = next.bodyHeight { value.bodyHeight = max(value.bodyHeight ?? 0, height) }
        value.headerHeight = max(value.headerHeight, next.headerHeight)
    }
}

private struct AppBottomSheetMeasurementGenerationKey: EnvironmentKey {
    static let defaultValue = 0
}

private extension EnvironmentValues {
    var appBottomSheetMeasurementGeneration: Int {
        get { self[AppBottomSheetMeasurementGenerationKey.self] }
        set { self[AppBottomSheetMeasurementGenerationKey.self] = newValue }
    }
}

private struct AppBottomSheetHeightReader: View {
    var isHeader = false
    @Environment(\.appBottomSheetMeasurementGeneration) private var generation

    var body: some View {
        GeometryReader { proxy in
            Color.clear.preference(
                key: AppBottomSheetContentHeightKey.self,
                value: AppBottomSheetContentMeasurement(
                    generation: generation,
                    bodyHeight: isHeader ? nil : proxy.size.height,
                    headerHeight: isHeader ? proxy.size.height : 0
                )
            )
        }
    }
}

extension AppBottomSheetConfiguration {
    /// Compact at ordinary text sizes, expandable for long translations and provider errors.
    static func signIn(accessibilityText: Bool = false) -> Self {
        Self(
            detents: [.height(460), .fraction(0.9)],
            initialDetent: accessibilityText ? .fraction(0.9) : .height(460),
            contentInteraction: .scrolls
        )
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
            .background { AppBottomSheetHeightReader(isHeader: true) }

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
    /// Mark the natural content stack INSIDE a ScrollView, after all of its padding. Do not
    /// measure the ScrollView's viewport or give the stack a viewport-dependent minimum height.
    /// Pair with `AppBottomSheetConfiguration(fitsContent: true)`; the presenter measures this
    /// single mounted tree while hidden, caps its height, then opens it. No duplicate view/tasks.
    func appBottomSheetContentHeight() -> some View {
        fixedSize(horizontal: false, vertical: true)
            .background { AppBottomSheetHeightReader() }
    }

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
    @State private var hasPresented = false
    /// A hidden sheet (several sit on every tab) must not re-render its content on each update of
    /// its host.
    @State private var isContentMounted = false
    /// The panel compares its layout by identity and re-lays the surface out for a new object, so
    /// the layout and the appearance are made once per configuration, not on every update.
    @State private var panelObjects = PanelObjects()
    @State private var presentationGeneration = 0
    @State private var presentationTask: Task<Void, Never>?
    /// How long the presentation spring below takes to come to rest.
    private static var presentationSettle: Duration { .milliseconds(450) }
    /// One frame and a little: long enough for freshly mounted content to lay out and report its
    /// size before the panel starts to move.
    private static var contentLayout: Duration { .milliseconds(34) }
    /// How long the native 0.24 s dismissal takes to come to rest.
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
                presentationTask?.cancel()
                presentationGeneration += 1
                hasPresented = false
                panelObjects.endPresentation()
                panelObjects.move(to: .hidden)
                coordinator?.unregister(id: id)
            }
            .onChange(of: isPresented) { synchronizePresentation($0) }
    }

    private var panelLayer: some View {
        Color.clear
            .floatingPanel(coordinator: AppFloatingPanelCoordinator.self, onEvent: handleEvent) { _ in
                panelContent
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(AppColor.surface)
                    .environment(\.appBottomSheetMeasurementGeneration, presentationGeneration)
                    .onPreferenceChange(AppBottomSheetContentHeightKey.self, perform: measureContent)
                    // `sheet.<id>` while presented: UI tests wait for a sheet to open and close.
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier(hasPresented ? "sheet.\(id)" : "")
                    .accessibilityAction(.escape) {
                        guard configuration.allowsInteractiveDismissal else { return }
                        isPresented = false
                    }
            }
            .floatingPanelLayout(panelObjects.layout(for: configuration))
            .floatingPanelSurfaceAppearance(panelObjects.appearance(cornerRadius: configuration.cornerRadius))
            .floatingPanelGrabberHandlePadding(10)
            .environment(\.appBottomSheetConfiguration, configuration)
            // The layer's controller takes every touch; with no sheet up they belong to the page.
            .allowsHitTesting(hasPresented)
    }

    private func measureContent(_ measurement: AppBottomSheetContentMeasurement) {
        guard hasPresented, measurement.generation == presentationGeneration else { return }
        panelObjects.measureContent(measurement)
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
            presentationTask?.cancel()
            presentationGeneration += 1
            let generation = presentationGeneration
            hasPresented = true
            panelObjects.beginPresentation(generation: generation)
            let wasMounted = isContentMounted || keepsContentMounted
            isContentMounted = true
            coordinator?.register(id: id) { isPresented = false }
            presentationTask = Task { @MainActor in
                if !wasMounted { try? await Task.sleep(for: Self.contentLayout) }
                // A timing guess alone is insufficient on a busy launch. The actual measurement
                // must belong to this opening, including when a different sheet just closed.
                while !panelObjects.isReadyToPresent {
                    guard !Task.isCancelled, hasPresented, presentationGeneration == generation else { return }
                    try? await Task.sleep(for: .milliseconds(16))
                }
                guard !Task.isCancelled, hasPresented, presentationGeneration == generation else { return }
                // The task's ViewModifier is a snapshot. Read the live native sizing state,
                // rather than reinstalling its captured fallback detent after the first layout.
                panelObjects.present()
                // Settled only once the spring has come to rest: the app tour measures a view
                // inside a sheet only then.
                try? await Task.sleep(for: Self.presentationSettle)
                guard !Task.isCancelled, hasPresented, presentationGeneration == generation else { return }
                coordinator?.setMotion(.settled, for: id)
            }
        } else {
            guard hasPresented else { return }
            presentationTask?.cancel()
            presentationGeneration += 1
            let generation = presentationGeneration
            hasPresented = false
            panelObjects.endPresentation()
            panelObjects.move(to: .hidden)
            coordinator?.unregister(id: id)
            onDismiss?()
            let onDismissed = onDismissed
            Task { @MainActor in
                try? await Task.sleep(for: Self.dismissalSettle)
                // Reported even if the sheet was shown again meanwhile: the host decides whether
                // its waiting work still applies.
                onDismissed?()
                try? await Task.sleep(for: Self.contentUnmount - Self.dismissalSettle)
                if !hasPresented, presentationGeneration == generation { isContentMounted = false }
            }
        }
    }

    private func handleEvent(_ event: AppFloatingPanelCoordinator.Event) {
        switch event {
        case let .ready(controller):
            panelObjects.connect(controller)
        case .geometryChanged, .updated:
            panelObjects.scheduleLayout()
        case let .stateChanged(state):
            guard state == .tip, isPresented else { return }
            isPresented = false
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
    private weak var controller: FloatingPanelController?
    private var configuration = AppBottomSheetConfiguration()
    private var contentMeasurement = AppBottomSheetContentMeasurement()
    private var presentationGeneration: Int?
    private var lastFittedConfiguration: AppBottomSheetConfiguration?
    private var layoutTask: Task<Void, Never>?
    private var layoutConfiguration: AppBottomSheetConfiguration?
    private var cachedLayout: AppFloatingPanelLayout?
    private var appearanceRadius: CGFloat?
    private var cachedAppearance: SurfaceAppearance?

    deinit { layoutTask?.cancel() }

    var isReadyToPresent: Bool {
        guard let controller, controller.view.window != nil,
              controller.view.bounds.height > 0 else { return false }
        return !configuration.fitsContent || hasFreshMeasurement
    }

    private var hasFreshMeasurement: Bool {
        guard let generation = presentationGeneration,
              contentMeasurement.generation == generation,
              let height = contentMeasurement.bodyHeight else { return false }
        return height.isFinite && height > 0
    }

    func connect(_ controller: FloatingPanelController) {
        self.controller = controller
        scheduleLayout()
    }

    func beginPresentation(generation: Int) {
        presentationGeneration = generation
    }

    func endPresentation() {
        presentationGeneration = nil
        layoutTask?.cancel()
    }

    func measureContent(_ measurement: AppBottomSheetContentMeasurement) {
        guard measurement.generation == presentationGeneration else { return }
        contentMeasurement = measurement
        scheduleLayout()
    }

    /// Content lives in a separate hosting tree. Its preferences must update the actual panel,
    /// even when the SwiftUI presenter has no reason to render again (for example, a room toggle
    /// or a delayed catalogue response). Reconcile after the wrapper applies its environment.
    func scheduleLayout() {
        layoutTask?.cancel()
        layoutTask = Task { @MainActor [weak self] in
            await Task.yield()
            guard !Task.isCancelled, let self, presentationGeneration != nil else { return }
            applyLayout(animated: true)
        }
    }

    func present() {
        guard isReadyToPresent else { return }
        layoutTask?.cancel()
        let layout = resolvedLayout()
        applyLayout(animated: false)
        move(to: layout.initialState)
    }

    /// Own motion in UIKit; dragging reports state through the delegate. A second state binding
    /// would let a delayed SwiftUI update interrupt the native presentation animation.
    func move(to state: FloatingPanelState) {
        controller?.move(
            to: state,
            animated: UIView.areAnimationsEnabled && !UIAccessibility.isReduceMotionEnabled
        )
    }

    func layout(for configuration: AppBottomSheetConfiguration) -> AppFloatingPanelLayout {
        self.configuration = configuration
        return resolvedLayout()
    }

    private func resolvedLayout() -> AppFloatingPanelLayout {
        let configuration = fittedConfiguration()
        if let cachedLayout, layoutConfiguration == configuration { return cachedLayout }
        let layout = AppFloatingPanelLayout(configuration: configuration)
        cachedLayout = layout
        layoutConfiguration = configuration
        return layout
    }

    private func fittedConfiguration() -> AppBottomSheetConfiguration {
        guard configuration.fitsContent else { return configuration }
        guard hasFreshMeasurement, let height = contentMeasurement.bodyHeight,
              let controller, controller.view.bounds.height > 0 else {
            // Keep the fitted anchor while closing, or while a new opening lays out hidden.
            return lastFittedConfiguration ?? configuration
        }
        let fitted = configuration.fitting(
            contentHeight: height + contentMeasurement.headerHeight,
            // Anchors use this exact superview, not a SwiftUI overlay's proposed size.
            containerHeight: controller.view.bounds.height,
            safeAreaTop: controller.view.safeAreaInsets.top,
            safeAreaBottom: controller.view.safeAreaInsets.bottom
        )
        lastFittedConfiguration = fitted
        return fitted
    }

    private func applyLayout(animated: Bool) {
        guard let controller else { return }
        let next = resolvedLayout()
        guard controller.layout !== next else { return }
        let update = {
            controller.layout = next
            controller.invalidateLayout()
        }
        if animated, controller.state != .hidden,
           UIView.areAnimationsEnabled, !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(
                withDuration: 0.32, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0,
                options: [.beginFromCurrentState, .allowUserInteraction], animations: update
            )
        } else {
            UIView.performWithoutAnimation(update)
        }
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
private final class AppFloatingPanelController: FloatingPanelController {
    var onGeometryChange: (() -> Void)?
    private var previousSize: CGSize = .zero
    private var previousInsets: UIEdgeInsets = .zero

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard view.bounds.size != previousSize || view.safeAreaInsets != previousInsets else { return }
        previousSize = view.bounds.size
        previousInsets = view.safeAreaInsets
        onGeometryChange?()
    }
}

@MainActor
private final class AppFloatingPanelCoordinator: NSObject, FloatingPanelCoordinator, FloatingPanelControllerDelegate {
    enum Event {
        case ready(FloatingPanelController)
        case geometryChanged
        case updated
        case stateChanged(FloatingPanelState)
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
        let controller = AppFloatingPanelController()
        controller.onGeometryChange = { action(.geometryChanged) }
        proxy = FloatingPanelProxy(controller: controller)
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
        // `addPanel` shows its initial anchor. Mount offscreen before SwiftUI draws the panel,
        // then let the modifier open it only after the content has been laid out.
        controller.move(to: .hidden, animated: false)
        action(.ready(controller))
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
        action(.updated)
    }

    func floatingPanelWillBeginDragging(_ fpc: FloatingPanelController) {
        action(.willBeginDragging)
    }

    func floatingPanelDidChangeState(_ fpc: FloatingPanelController) {
        action(.stateChanged(fpc.state))
    }

    func floatingPanel(
        _ fpc: FloatingPanelController, animatorForPresentingTo state: FloatingPanelState
    ) -> UIViewPropertyAnimator {
        UIViewPropertyAnimator(duration: 0.32, dampingRatio: 1)
    }

    func floatingPanel(
        _ fpc: FloatingPanelController, animatorForDismissingWith velocity: CGVector
    ) -> UIViewPropertyAnimator {
        UIViewPropertyAnimator(duration: 0.24, curve: .easeOut)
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
