import SwiftUI

nonisolated struct ActivityReporter: Sendable {
    let action: @MainActor @Sendable (ActivityAction, ActivityProps?, ActivityContext?) -> Void
    let actionOnConnect: @MainActor @Sendable (ActivityAction, ActivityProps?) -> Void
    let enterOverlay: @MainActor @Sendable (TrackedRoute) -> Void
    let leaveOverlay: @MainActor @Sendable (TrackedRoute) -> Void

    static let disabled = ActivityReporter(
        action: { _, _, _ in },
        actionOnConnect: { _, _ in },
        enterOverlay: { _ in },
        leaveOverlay: { _ in }
    )

    @MainActor
    func callAsFunction(_ name: ActivityAction, _ props: ActivityProps? = nil, context: ActivityContext? = nil) {
        action(name, props, context)
    }
}

extension ActivityReporter {
    @MainActor
    init(tracker: ActivityTracker) {
        self.init(
            action: { [weak tracker] in tracker?.action($0, props: $1, context: $2) },
            actionOnConnect: { [weak tracker] in tracker?.actionOnConnect($0, props: $1) },
            enterOverlay: { [weak tracker] in tracker?.enterOverlay($0) },
            leaveOverlay: { [weak tracker] in tracker?.leaveOverlay($0) }
        )
    }
}

private struct ActivityReporterKey: EnvironmentKey {
    static let defaultValue = ActivityReporter.disabled
}

extension EnvironmentValues {
    var activity: ActivityReporter {
        get { self[ActivityReporterKey.self] }
        set { self[ActivityReporterKey.self] = newValue }
    }
}

extension View {
    func activityOverlay(_ screen: ActivityScreen, detail: String?, isPresented: Bool) -> some View {
        modifier(ActivityOverlayModifier(screen: screen, detail: detail, isPresented: isPresented))
    }
}

private struct ActivityOverlayModifier: ViewModifier {
    let screen: ActivityScreen
    let detail: String?
    let isPresented: Bool

    @Environment(\.activity) private var activity
    @State private var visit: TrackedRoute?

    func body(content: Content) -> some View {
        content
            .onAppear { sync(isPresented) }
            .onChange(of: isPresented) { sync($0) }
            .onDisappear { sync(false) }
    }

    private func sync(_ presented: Bool) {
        if presented, visit == nil {
            let route = TrackedRoute(screen, context: ActivityContext(detail: detail))
            visit = route
            activity.enterOverlay(route)
        } else if !presented, let route = visit {
            visit = nil
            activity.leaveOverlay(route)
        }
    }
}
