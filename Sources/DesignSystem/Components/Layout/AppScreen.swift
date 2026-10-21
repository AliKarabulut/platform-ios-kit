import SwiftUI
import UIKit

/// A screen draws only its own blocks; it never adds an outer `ScrollView`, side padding, a top gap,
/// tab-bar clearance or the offline banner itself.
struct AppScreen<Header: View, Content: View, Footer: View>: View {
    enum Placement {
        case tab
        case pushed
    }

    enum Kind {
        case scroll
        case lazyScroll
        case fixed
        case native
    }

    private let localize: @MainActor (_ key: String, _ fallback: String) -> String
    private let placement: Placement
    private let kind: Kind
    private let spacing: CGFloat
    private let topPadding: CGFloat
    private let showsOfflineBanner: Bool
    private let onRefresh: (@MainActor () async -> Void)?
    private let header: () -> Header
    private let content: () -> Content
    private let footer: () -> Footer
    private var showsScrollToTop = false

    init(
        localize: @escaping @MainActor (_ key: String, _ fallback: String) -> String,
        placement: Placement = .pushed,
        kind: Kind = .scroll,
        spacing: CGFloat = AppSpacing.six,
        topPadding: CGFloat = AppSpacing.four,
        showsOfflineBanner: Bool = true,
        onRefresh: (@MainActor () async -> Void)? = nil,
        @ViewBuilder header: @escaping () -> Header,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder footer: @escaping () -> Footer
    ) {
        self.localize = localize
        self.placement = placement
        self.kind = kind
        self.spacing = spacing
        self.topPadding = topPadding
        self.showsOfflineBanner = showsOfflineBanner
        self.onRefresh = onRefresh
        self.header = header
        self.content = content
        self.footer = footer
    }

    /// Starts at the navigation header's 44 pt row, so the first frame lays the content where it
    /// will stay instead of jumping down once the header is measured.
    @State private var headerHeight: CGFloat = AppLayout.minimumTouchTarget
    @State private var footerHeight: CGFloat = 0
    /// Held without observing it: a scroll re-renders only the header (and the back-to-top button),
    /// never the page.
    @State private var headerScroll = HeaderScrollTracker()
    @State private var topButton = ScrollToTopTracker()
    @StateObject private var padKeyboard = PadKeyboardTracker()
    @Environment(\.appTabBarScrollState) private var tabBarScroll

    private var hasHeader: Bool { Header.self != EmptyView.self }
    private var hasFooter: Bool { Footer.self != EmptyView.self }
    private var scrolls: Bool { kind == .scroll || kind == .lazyScroll }
    private var headerFloats: Bool { hasHeader && scrolls }

    var body: some View {
        GeometryReader { proxy in
            let safeBottom = proxy.safeAreaInsets.bottom
            // The tab pager already lets the keyboard cover its pages.
            let keyboardLift = placement == .tab ? 0 : padKeyboard.lift(above: safeBottom)
            ZStack(alignment: .top) {
                framedBody(
                    viewportHeight: max(0, proxy.size.height - footerHeight - (hasFooter ? 0 : keyboardLift)),
                    safeBottom: safeBottom
                )
                    .environment(\.appScreenSize, proxy.size)
                    .safeAreaInset(edge: .top, spacing: 0) {
                        if hasHeader, !scrolls { headerLayer }
                    }
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        footerLayer(safeBottom: safeBottom, keyboardLift: keyboardLift)
                    }

                // The bars sit beside the page, not on it: a modifier on the scroll view can be
                // carried along with its content and scroll away with it.
                TopBar(
                    tracker: headerScroll,
                    statusTop: proxy.safeAreaInsets.top,
                    headerHeight: headerHeight,
                    showsHeader: headerFloats,
                    fades: scrolls
                ) { headerLayer }
                .ignoresSafeArea(.container, edges: .top)

                if scrolls, !hasFooter {
                    EdgeFade(edge: .bottom)
                        .frame(height: max(safeBottom, deviceInsets.bottom))
                        .frame(maxHeight: .infinity, alignment: .bottom)
                        .ignoresSafeArea(.container, edges: .bottom)
                        .allowsHitTesting(false)
                }
            }
        }
        // On iPad the keyboard is followed by `padKeyboard`, never by the system safe area too.
        .ignoresSafeArea(PadKeyboardTracker.isActive ? .keyboard : [], edges: .bottom)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) {
            padKeyboard.received($0)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillChangeFrameNotification)) {
            padKeyboard.received($0)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) {
            padKeyboard.received($0)
        }
        .background(AppColor.background.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .background { if placement == .pushed { InteractivePopEnabler() } }
    }

    /// Read from the window: the tabs' pager reaches under the home indicator and so hands its pages
    /// no bottom safe area.
    private var deviceInsets: UIEdgeInsets {
        (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.keyWindow?.safeAreaInsets ?? .zero
    }

    // MARK: Body

    @ViewBuilder
    private func framedBody(viewportHeight: CGFloat, safeBottom: CGFloat) -> some View {
        switch kind {
        case .scroll, .lazyScroll:
            scrollBody(viewportHeight: viewportHeight, safeBottom: safeBottom)
        case .fixed:
            // A fixed page is laid out in exactly the space it has, so its spacers and flexible
            // frames fill it as before; content taller than that (a small phone, a large text
            // size, the keyboard up) scrolls instead of pushing the footer off the screen.
            GeometryReader { space in
                ScrollView {
                    FixedPageLayout(height: space.size.height) {
                        column(lazy: false)
                            .padding(.bottom, bottomPadding(safeBottom: safeBottom))
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .modifier(HiddenScrollEdgeEffect())
            }
        case .native:
            content()
                .scrollContentBackground(.hidden)
                .modifier(NativeContentTopMargin())
                .background { scrollObserver() }
        }
    }

    @ViewBuilder
    private func scrollBody(viewportHeight: CGFloat, safeBottom: CGFloat) -> some View {
        let scroll = ScrollViewReader { proxy in ScrollView {
            // The top of the content, read in the scroll view's own space: how far it has moved
            // up is how far the page has scrolled. Read here rather than from UIKit, so it is
            // always this page's scroll view, never another tab's or a shelf inside the page.
            Color.clear.frame(height: 0).id(AppScreenMetrics.topAnchorID)
                .background(GeometryReader { anchor in
                    let top = anchor.frame(in: .named(AppScreenMetrics.scrollSpace)).minY
                    Color.clear
                        .onAppear { scrolled(to: -top, viewportHeight: viewportHeight) }
                        .onChange(of: top) { scrolled(to: -$0, viewportHeight: viewportHeight) }
                })
            column(lazy: kind == .lazyScroll)
                .environment(\.appScreenFillBottom, viewportHeight - bottomPadding(safeBottom: safeBottom))
                .environment(\.appScreenScroller, AppScreenScroller(proxy: proxy, viewportHeight: viewportHeight))
                .padding(.bottom, bottomPadding(safeBottom: safeBottom))
                .frame(maxWidth: .infinity, minHeight: viewportHeight, alignment: .top)
                .coordinateSpace(name: AppScreenFill.coordinateSpace)
        }
        // Beside the scroll view, never inside its content: a UIKit view in the content takes the
        // touches meant for the header above it.
        .coordinateSpace(name: AppScreenMetrics.scrollSpace)
        .background { scrollObserver() }
        .overlay(alignment: .bottomTrailing) { scrollToTopOverlay(proxy: proxy, safeBottom: safeBottom) }
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(kind == .lazyScroll ? .immediately : .interactively)

        if let onRefresh {
            scroll.bookRefreshable(
                accessibilityLabel: localize("common.refreshing", "Refreshing"),
                indicatorTopInset: headerFloats ? headerHeight : 0,
                action: onRefresh
            )
        } else {
            scroll
        }
    }

    private func scrolled(to scrollY: CGFloat, viewportHeight: CGFloat) {
        headerScroll.scrolledUnder(scrollY)
        if headerFloats { headerScroll.scrolled(to: scrollY, travel: headerHeight) }
        topButton.scrolled(to: scrollY, threshold: viewportHeight)
    }

    /// UIKit supplies progress and user-driven tab-bar motion independently of pull-to-refresh.
    @ViewBuilder
    private func scrollObserver() -> some View {
        if showsScrollToTop || (placement == .tab && tabBarScroll != nil) {
            let button = topButton
            ScrollOffsetObserver(
                onScroll: { _ in },
                onProgress: { value in
                    guard showsScrollToTop else { return }
                    button.progressed(to: value)
                },
                onScrollActivity: { offset, isInteracting in
                    guard placement == .tab else { return }
                    tabBarScroll?.scrolled(to: offset, isInteracting: isInteracting)
                }
            )
        }
    }

    @ViewBuilder
    private func scrollToTopOverlay(proxy: ScrollViewProxy, safeBottom: CGFloat) -> some View {
        if showsScrollToTop {
            ScrollToTopButton(
                tracker: topButton,
                accessibilityLabel: localize("common.backToTop", "Back to top")
            ) {
                proxy.scrollTo(AppScreenMetrics.topAnchorID, anchor: .top)
            }
            .padding(.trailing, AppSpacing.five)
            .padding(.bottom, max(safeBottom, AppSpacing.four) + AppSpacing.two)
        }
    }

    @ViewBuilder
    private func column(lazy: Bool) -> some View {
        // Leading, as a React Native column stretches its children and starts their text at the
        // leading edge: a heading narrower than the column is not centred. A child that is meant
        // to be centred says so with its own full-width frame.
        Group {
            if lazy {
                LazyVStack(alignment: .leading, spacing: spacing) { stackedContent }
            } else {
                VStack(alignment: .leading, spacing: spacing) { stackedContent }
            }
        }
        .padding(.horizontal, AppSpacing.four)
        .padding(.top, topInset)
        .frame(maxWidth: AppLayout.maximumContentWidth, maxHeight: kind == .fixed ? .infinity : nil, alignment: .top)
    }

    private var topInset: CGFloat {
        if headerFloats { return headerHeight + AppScreenMetrics.headerContentGap }
        return hasHeader ? AppScreenMetrics.headerContentGap : topPadding
    }

    @ViewBuilder private var stackedContent: some View {
        if showsOfflineBanner { OfflineBanner(localize: localize) }
        content()
    }

    private func bottomPadding(safeBottom: CGFloat) -> CGFloat {
        if placement == .tab { return hasFooter ? AppSpacing.four : AppLayout.tabBarClearance }
        if hasFooter { return AppSpacing.four }
        return AppScreenMetrics.bottomInset(safeAreaBottom: safeBottom) - safeBottom
    }

    // MARK: Header

    private var headerLayer: some View {
        VStack(spacing: AppSpacing.three) {
            HeaderFadeReader { header() }
            if kind == .native, showsOfflineBanner { OfflineBanner(localize: localize) }
        }
        .padding(.horizontal, AppSpacing.four)
        .frame(maxWidth: AppLayout.maximumContentWidth)
        .frame(maxWidth: .infinity)
        .background(AppColor.background)
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { headerHeight = proxy.size.height }
                    .onChange(of: proxy.size.height) { headerHeight = $0 }
            }
        }
    }

    // MARK: Footer

    @ViewBuilder
    private func footerLayer(safeBottom: CGFloat, keyboardLift: CGFloat) -> some View {
        if hasFooter {
            VStack(spacing: AppSpacing.two) { footer() }
                .padding(.horizontal, AppSpacing.four)
                .frame(maxWidth: AppLayout.maximumContentWidth)
                .padding(.top, AppSpacing.three)
                // A tab footer sits above the host's floating tab bar; its scroll content only
                // needs the ordinary gap because the safe-area inset already reserves this layer.
                .padding(.bottom, placement == .tab
                    ? max(0, AppLayout.tabBarClearance - safeBottom)
                    : AppScreenMetrics.bottomInset(safeAreaBottom: safeBottom) - safeBottom + keyboardLift)
                .frame(maxWidth: .infinity)
                .background(AppColor.background)
                .overlay(alignment: .top) {
                    Rectangle().fill(AppColor.separator).frame(height: 1 / UIScreen.main.scale)
                }
                .background {
                    GeometryReader { proxy in
                        Color.clear
                            .onAppear { footerHeight = proxy.size.height }
                            .onChange(of: proxy.size.height) { footerHeight = $0 }
                    }
                }
        } else if keyboardLift > 0 {
            Color.clear.frame(height: keyboardLift)
        }
    }
}

/// A fixed page's scroll view is not seen as one: no soft edge drawn over its top and bottom.
private struct HiddenScrollEdgeEffect: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.scrollEdgeEffectHidden(true, for: .all)
        } else {
            content
        }
    }
}

/// Proposes a fixed page's own height to its content (a scroll view proposes none) and grows to the
/// content's height only when the content cannot fit in it.
private struct FixedPageLayout: Layout {
    let height: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let page = subviews.first else { return .zero }
        let size = page.sizeThatFits(ProposedViewSize(width: proposal.width, height: height))
        return CGSize(width: proposal.width ?? size.width, height: max(height, size.height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        subviews.first?.place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(width: bounds.width, height: bounds.height)
        )
    }
}

struct ScrollOffsetObserver: UIViewRepresentable {
    let onScroll: @MainActor (CGFloat) -> Void
    var onProgress: (@MainActor (CGFloat) -> Void)?
    var onScrollActivity: (@MainActor (_ offset: CGFloat, _ isInteracting: Bool) -> Void)?

    func makeUIView(context: Context) -> ObserverView {
        let view = ObserverView()
        view.isUserInteractionEnabled = false
        view.onScroll = onScroll
        view.onProgress = onProgress
        view.onScrollActivity = onScrollActivity
        return view
    }

    func updateUIView(_ view: ObserverView, context: Context) {
        view.onScroll = onScroll
        view.onProgress = onProgress
        view.onScrollActivity = onScrollActivity
    }

    static func dismantleUIView(_ view: ObserverView, coordinator: ()) {
        view.detach()
    }

    final class ObserverView: UIView {
        var onScroll: (@MainActor (CGFloat) -> Void)?
        var onProgress: (@MainActor (CGFloat) -> Void)?
        var onScrollActivity: (@MainActor (CGFloat, Bool) -> Void)?
        private weak var scrollView: UIScrollView?
        private var observation: NSKeyValueObservation?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { detach() } else { attachSoon() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            if scrollView == nil { attachSoon() }
        }

        func detach() {
            observation?.invalidate()
            observation = nil
            scrollView = nil
        }

        private func attachSoon() {
            DispatchQueue.main.async { [weak self] in self?.attach() }
        }

        private func attach() {
            guard scrollView == nil, window != nil, let found = findScrollView() else { return }
            scrollView = found
            observation = found.observe(\.contentOffset, options: [.initial, .new]) { [weak self] scrollView, _ in
                MainActor.assumeIsolated {
                    let y = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
                    self?.onScroll?(y)
                    let range = max(0, scrollView.contentSize.height + scrollView.adjustedContentInset.top
                        + scrollView.adjustedContentInset.bottom - scrollView.bounds.height)
                    // Clamp rubber-banding at both ends so a bounce cannot reverse the bar.
                    self?.onScrollActivity?(
                        min(range, max(0, y)),
                        scrollView.isTracking || scrollView.isDragging || scrollView.isDecelerating
                    )
                    if let onProgress = self?.onProgress {
                        onProgress(range > 0 ? min(1, max(0, y / range)) : 0)
                    }
                }
            }
        }

        /// SwiftUI's scroll view may reach under the safe areas, so its frame is matched by column
        /// and by covering this view, the smallest such scroll view winning (an enclosing pager is
        /// larger).
        private func findScrollView() -> UIScrollView? {
            guard bounds.width > 0, bounds.height > 0 else { return nil }
            let target = convert(bounds, to: nil)
            var ancestor = superview
            for _ in 0..<6 {
                guard let current = ancestor else { return nil }
                var best: (scrollView: UIScrollView, height: CGFloat)?
                Self.collect(in: current, target: target, depth: 4, excluding: self, best: &best)
                if let best { return best.scrollView }
                ancestor = current.superview
            }
            return nil
        }

        private static func collect(
            in view: UIView,
            target: CGRect,
            depth: Int,
            excluding excluded: UIView,
            best: inout (scrollView: UIScrollView, height: CGFloat)?
        ) {
            for subview in view.subviews where subview !== excluded {
                if let scrollView = subview as? UIScrollView {
                    let frame = scrollView.convert(scrollView.bounds, to: nil)
                    // It spans the whole of this view: a horizontal shelf inside the page, which
                    // may sit across its centre, does not.
                    if abs(frame.minX - target.minX) < 1, abs(frame.width - target.width) < 1,
                       frame.minY <= target.minY + 1, frame.maxY >= target.maxY - 1,
                       frame.height < (best?.height ?? .infinity) {
                        best = (scrollView, frame.height)
                    }
                }
                if depth > 0 {
                    collect(in: subview, target: target, depth: depth - 1, excluding: excluded, best: &best)
                }
            }
        }
    }
}

/// A `Form` / `List` starts its first section about 35 pt below the header; the shared header gap
/// replaces that where the API exists (iOS 17). On iOS 16 the system margin stays.
private struct NativeContentTopMargin: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 17.0, *) {
            content.contentMargins(.top, AppScreenMetrics.headerContentGap, for: .scrollContent)
        } else {
            content
        }
    }
}

/// On iPad the page lifts its footer over the keyboard itself rather than through SwiftUI's keyboard
/// safe area. With a hardware keyboard or Apple Pencil iPadOS shows a small floating bar: it reports
/// the bar's height and then takes it back, so following every report lifted the footer and dropped
/// it again under the bar. iPadOS says ahead when the bar is coming, so its first height is kept for
/// as long as it is up: the footer moves once, to the right place.
@MainActor
private final class PadKeyboardTracker: ObservableObject {
    static let isActive = UIDevice.current.userInterfaceIdiom == .pad
    /// Used only when the floating bar comes without reporting any height.
    private static let floatingBarFallback: CGFloat = 76

    /// How far the keyboard reaches up from the bottom of the window.
    @Published private(set) var height: CGFloat = 0
    private var isShown = false
    /// The floating bar's height, kept while it is up.
    private var barHeight: CGFloat?

    private static var barExpected: Bool {
        guard let context = UITextInputContext.current() else { return false }
        return context.isHardwareKeyboardInputExpected || context.isPencilInputExpected
    }

    func lift(above safeBottom: CGFloat) -> CGFloat { max(0, height - safeBottom) }

    func received(_ notification: Notification) {
        guard Self.isActive else { return }
        let reported = overlap(notification)
        if notification.name == UIResponder.keyboardWillHideNotification {
            isShown = false
            barHeight = nil
        } else if !isShown, reported > 0 || notification.name == UIResponder.keyboardWillShowNotification {
            isShown = true
            if Self.barExpected { barHeight = reported > 0 ? reported : Self.floatingBarFallback }
        }
        // A taller report while the bar is kept is the full keyboard opened from it.
        let target = isShown ? max(reported, barHeight ?? 0) : 0
        guard target != height else { return }
        withAnimation(.easeOut(duration: duration(notification))) { height = target }
    }

    private func duration(_ notification: Notification) -> Double {
        let value = notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey] as? Double
        return value.map { $0 > 0 ? $0 : 0.25 } ?? 0.25
    }

    private func overlap(_ notification: Notification) -> CGFloat {
        guard let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect,
              let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
              let window = scene.keyWindow
        else { return 0 }
        let local = window.convert(frame, from: scene.screen.coordinateSpace)
        return max(0, window.bounds.maxY - local.minY)
    }
}

@MainActor
private final class ScrollToTopTracker: ObservableObject {
    @Published private(set) var isVisible = false
    @Published private(set) var progress: CGFloat = 0

    func scrolled(to scrollY: CGFloat, threshold: CGFloat) {
        let next = scrollY > max(threshold, 400)
        if next != isVisible { isVisible = next }
    }

    func progressed(to value: CGFloat) {
        let stepped = (value * 50).rounded() / 50
        if stepped != progress { progress = stepped }
    }
}

private struct ScrollToTopButton: View {
    @ObservedObject var tracker: ScrollToTopTracker
    let accessibilityLabel: String
    let action: @MainActor () -> Void

    var body: some View {
        ZStack {
            if tracker.isVisible {
                ScrollToTopBubble(progress: tracker.progress, accessibilityLabel: accessibilityLabel, action: action)
                    .transition(.identity)
            }
        }
        .frame(width: 58, height: 58)
    }
}

private struct ScrollToTopBubble: View {
    let progress: CGFloat
    let accessibilityLabel: String
    let action: @MainActor () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var arrowY: CGFloat = 0
    @State private var arrowOpacity: Double = 1
    @State private var squish: CGFloat = 1

    var body: some View {
        Button {
            AppHaptics.play()
            launch()
            withAnimation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.9)) { action() }
        } label: {
            ZStack {
                Circle().fill(AppColor.accent)
                Circle()
                    .stroke(AppColor.accentInk.opacity(0.22), lineWidth: 3)
                    .padding(4)
                Circle()
                    .trim(from: 0, to: max(0.02, progress))
                    .stroke(AppColor.accentInk, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .padding(4)
                    .animation(.easeOut(duration: 0.2), value: progress)
                Image(systemName: "arrow.up")
                    .font(.system(size: 18, weight: .heavy))
                    .foregroundStyle(AppColor.accentInk)
                    .offset(y: arrowY)
                    .opacity(arrowOpacity)
            }
            .frame(width: 54, height: 54)
            .clipShape(Circle())
            .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
            .scaleEffect(x: squish, y: 2 - squish)
            .contentShape(Circle())
        }
        .buttonStyle(ScrollToTopPressStyle())
        .accessibilityLabel(accessibilityLabel)
        .scaleEffect(shown ? 1 : 0.2)
        .rotationEffect(.degrees(shown || reduceMotion ? 0 : -140))
        .offset(y: shown || reduceMotion ? 0 : 24)
        .opacity(shown ? 1 : 0)
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.2) : .spring(response: 0.5, dampingFraction: 0.62)) {
                shown = true
            }
        }
    }

    private func launch() {
        guard !reduceMotion else { return }
        withAnimation(.spring(response: 0.18, dampingFraction: 0.5)) { squish = 1.12 }
        withAnimation(.spring(response: 0.3, dampingFraction: 0.55).delay(0.12)) { squish = 1 }
        withAnimation(.easeIn(duration: 0.2)) {
            arrowY = -40
            arrowOpacity = 0
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.22) {
            arrowY = 34
            withAnimation(.spring(response: 0.42, dampingFraction: 0.6)) {
                arrowY = 0
                arrowOpacity = 1
            }
        }
    }
}

private struct ScrollToTopPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

private final class HeaderScrollTracker: ObservableObject {
    @Published private(set) var offset: CGFloat = 0
    @Published private(set) var fade: CGFloat = 0
    private var previousScrollY: CGFloat?

    func scrolledUnder(_ scrollY: CGFloat) {
        let next = EdgeFade.revealed(scrolledBy: scrollY)
        if next != fade { fade = next }
    }

    func scrolled(to scrollY: CGFloat, travel: CGFloat) {
        defer { previousScrollY = scrollY }
        guard let previousScrollY else { return }
        let next = ScrollAwareHeaderMath.nextOffset(
            current: offset, scrollY: scrollY, previousScrollY: previousScrollY, travel: travel
        )
        if next != offset { offset = next }
    }
}

private struct TopBar<Header: View>: View {
    @ObservedObject var tracker: HeaderScrollTracker
    let statusTop: CGFloat
    let headerHeight: CGFloat
    let showsHeader: Bool
    let fades: Bool
    @ViewBuilder let header: () -> Header

    private var fadeShare: CGFloat { 0.6 }
    private static var pressOverhang: CGFloat { 16 }

    var body: some View {
        VStack(spacing: 0) {
            AppColor.background
                .frame(height: statusTop)
                .allowsHitTesting(false)
            if showsHeader {
                header()
                    .fixedSize(horizontal: false, vertical: true)
                    .environment(\.headerControlsOpacity, controlsOpacity)
                    .frame(height: max(0, headerHeight + tracker.offset), alignment: .bottom)
                    // Only the top edge hides the header as it scrolls away; the others leave room
                    // for a pressed button, which grows past the header's frame.
                    .mask {
                        Rectangle().padding(EdgeInsets(
                            top: 0,
                            leading: -Self.pressOverhang,
                            bottom: -Self.pressOverhang,
                            trailing: -Self.pressOverhang
                        ))
                    }
                    .allowsHitTesting(headerHeight == 0 || tracker.offset > -headerHeight)
            }
            if fades {
                EdgeFade(edge: .top, from: 1)
                    .frame(height: AppScreenMetrics.edgeFade)
                    .opacity(tracker.fade)
                    .allowsHitTesting(false)
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var controlsOpacity: CGFloat {
        guard headerHeight > 0 else { return 1 }
        return max(0, 1 + tracker.offset / (headerHeight * fadeShare))
    }
}

private struct HeaderFadeReader<Content: View>: View {
    @Environment(\.headerControlsOpacity) private var opacity
    @ViewBuilder let content: () -> Content

    var body: some View { content().opacity(opacity) }
}

private extension EnvironmentValues {
    @Entry var headerControlsOpacity: CGFloat = 1
}

nonisolated enum AppScreenMetrics {
    static let topAnchorID = "app-screen.top"
    static let headerContentGap: CGFloat = AppSpacing.four
    static let scrollSpace = "app-screen.scroll"
    static let edgeFade: CGFloat = AppSpacing.five
    static let bottomGap: CGFloat = AppSpacing.two
    static let bottomMinimum: CGFloat = AppSpacing.four

    static func bottomInset(safeAreaBottom: CGFloat) -> CGFloat {
        max(safeAreaBottom + bottomGap, bottomMinimum)
    }
}

private struct AppScreenSizeKey: EnvironmentKey {
    static let defaultValue: CGSize = .zero
}

extension EnvironmentValues {
    var appScreenSize: CGSize {
        get { self[AppScreenSizeKey.self] }
        set { self[AppScreenSizeKey.self] = newValue }
    }
}

/// The environment value is set inside the frame, so a screen reads it here rather than with an
/// `@Environment` of its own (which would sit above the frame and see `.zero`).
struct AppScreenSizeReader<Content: View>: View {
    @Environment(\.appScreenSize) private var size
    @ViewBuilder let content: (CGSize) -> Content

    var body: some View { content(size) }
}

extension AppScreen {
    func scrollToTopButton(_ enabled: Bool = true) -> AppScreen {
        var copy = self
        copy.showsScrollToTop = enabled
        return copy
    }
}

// MARK: Optional slots

extension AppScreen where Header == EmptyView, Footer == EmptyView {
    init(
        localize: @escaping @MainActor (_ key: String, _ fallback: String) -> String,
        placement: Placement = .pushed,
        kind: Kind = .scroll,
        spacing: CGFloat = AppSpacing.six,
        topPadding: CGFloat = AppSpacing.four,
        showsOfflineBanner: Bool = true,
        onRefresh: (@MainActor () async -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.init(
            localize: localize, placement: placement, kind: kind, spacing: spacing, topPadding: topPadding,
            showsOfflineBanner: showsOfflineBanner, onRefresh: onRefresh,
            header: { EmptyView() }, content: content, footer: { EmptyView() }
        )
    }
}

extension AppScreen where Footer == EmptyView {
    init(
        localize: @escaping @MainActor (_ key: String, _ fallback: String) -> String,
        placement: Placement = .pushed,
        kind: Kind = .scroll,
        spacing: CGFloat = AppSpacing.six,
        topPadding: CGFloat = AppSpacing.four,
        showsOfflineBanner: Bool = true,
        onRefresh: (@MainActor () async -> Void)? = nil,
        @ViewBuilder header: @escaping () -> Header,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.init(
            localize: localize, placement: placement, kind: kind, spacing: spacing, topPadding: topPadding,
            showsOfflineBanner: showsOfflineBanner, onRefresh: onRefresh,
            header: header, content: content, footer: { EmptyView() }
        )
    }
}

extension AppScreen where Header == EmptyView {
    init(
        localize: @escaping @MainActor (_ key: String, _ fallback: String) -> String,
        placement: Placement = .pushed,
        kind: Kind = .scroll,
        spacing: CGFloat = AppSpacing.six,
        topPadding: CGFloat = AppSpacing.four,
        showsOfflineBanner: Bool = true,
        onRefresh: (@MainActor () async -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder footer: @escaping () -> Footer
    ) {
        self.init(
            localize: localize, placement: placement, kind: kind, spacing: spacing, topPadding: topPadding,
            showsOfflineBanner: showsOfflineBanner, onRefresh: onRefresh,
            header: { EmptyView() }, content: content, footer: footer
        )
    }
}

// MARK: Revealing content that appears below the fold

/// The page's scroll view and the height it shows above the footer, for content that must bring
/// itself into view (`revealInAppScreenOnAppear`).
struct AppScreenScroller {
    let proxy: ScrollViewProxy
    let viewportHeight: CGFloat
}

private struct AppScreenScrollerKey: EnvironmentKey {
    static let defaultValue: AppScreenScroller? = nil
}

extension EnvironmentValues {
    var appScreenScroller: AppScreenScroller? {
        get { self[AppScreenScrollerKey.self] }
        set { self[AppScreenScrollerKey.self] = newValue }
    }
}

extension View {
    /// When this view appears (after its insertion has laid out) and its bottom lies below the
    /// visible part of the page (above the footer), the page scrolls just enough to show it all;
    /// a view already in view does not move the page. `id` must be unique on the page.
    func revealInAppScreenOnAppear(id: String) -> some View {
        modifier(AppScreenRevealModifier(id: id))
    }
}

private struct AppScreenRevealModifier: ViewModifier {
    let id: String
    @Environment(\.appScreenScroller) private var scroller
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var bottom: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .id(id)
            .background {
                GeometryReader { proxy in
                    let maxY = proxy.frame(in: .named(AppScreenMetrics.scrollSpace)).maxY
                    Color.clear
                        .onAppear { bottom = maxY }
                        .onChange(of: maxY) { bottom = $0 }
                }
            }
            .task {
                try? await Task.sleep(for: .milliseconds(220))
                guard !Task.isCancelled, let scroller, bottom > scroller.viewportHeight - AppSpacing.two else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.3)) {
                    scroller.proxy.scrollTo(id, anchor: .bottom)
                }
            }
    }
}

// MARK: Filling the rest of the page

private struct AppScreenFillBottomKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
    var appScreenFillBottom: CGFloat? {
        get { self[AppScreenFillBottomKey.self] }
        set { self[AppScreenFillBottomKey.self] = newValue }
    }
}

enum AppScreenFill {
    static let coordinateSpace = "AppScreen.column"
}

extension View {
    /// A scroll view proposes no height, so `maxHeight: .infinity` alone cannot fill the page.
    func appScreenFill() -> some View {
        modifier(AppScreenFillModifier())
    }
}

private struct AppScreenFillModifier: ViewModifier {
    @Environment(\.appScreenFillBottom) private var bottom
    @State private var top: CGFloat?

    func body(content: Content) -> some View {
        if let bottom {
            content
                .frame(maxWidth: .infinity, minHeight: top.map { max(0, bottom - $0) })
                .background {
                    GeometryReader { proxy in
                        let minY = proxy.frame(in: .named(AppScreenFill.coordinateSpace)).minY
                        Color.clear
                            .onAppear { top = minY }
                            .onChange(of: minY) { top = $0 }
                    }
                }
        } else {
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
