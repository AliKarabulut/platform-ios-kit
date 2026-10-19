import SwiftUI
import UIKit

struct NavigationHeader: View {
    struct Action {
        let title: String
        var systemImage: String?
        var isDisabled = false
        var isLoading = false
        let perform: @MainActor () -> Void
    }

    let title: String
    let backAccessibilityLabel: String
    var backLabel: String?
    var onBack: (@MainActor () -> Void)?
    var action: Action?

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationHeaderLayout {
            Button {
                AppHaptics.play()
                if let onBack { onBack() } else { dismiss() }
            } label: {
                Image(systemName: "chevron.backward")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppColor.text)
                    .frame(width: AppLayout.minimumTouchTarget, height: AppLayout.minimumTouchTarget)
                    .contentShape(Circle())
                    .headerGlass(in: Circle())
            }
            .buttonStyle(HeaderButtonStyle())
            .accessibilityLabel(backLabel ?? backAccessibilityLabel)
            .accessibilityIdentifier("nav.back")

            Text(title)
                .appText(AppType.headline)
                .foregroundStyle(AppColor.text)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)

            actionView
        }
        .frame(minHeight: 44)
        .padding(.bottom, AppSpacing.one)
    }

    @ViewBuilder private var actionView: some View {
        if let action {
            Button {
                AppHaptics.play()
                action.perform()
            } label: {
                Group {
                    if action.isLoading {
                        ProgressView().tint(AppColor.accent)
                            .frame(width: 44, height: 44)
                    } else if let systemImage = action.systemImage {
                        Image(systemName: systemImage).font(.system(size: 19))
                            .frame(width: 44, height: 44)
                    } else {
                        Text(action.title).appText(AppType.subhead, weight: .semibold)
                            .lineLimit(1)
                            .padding(.horizontal, AppSpacing.three)
                            .frame(minWidth: 44, minHeight: 44)
                    }
                }
                .foregroundStyle(AppColor.accent)
                .contentShape(Capsule())
                .headerGlass(in: Capsule())
            }
            .buttonStyle(HeaderButtonStyle())
            .disabled(action.isDisabled || action.isLoading)
            .opacity(action.isDisabled || action.isLoading ? 0.35 : 1)
            .accessibilityLabel(action.title)
            .accessibilityIdentifier("nav.action")
        } else {
            Color.clear.frame(width: 0, height: 0)
        }
    }
}

extension View {
    @ViewBuilder func headerGlass(in shape: some Shape) -> some View {
        if #available(iOS 26.0, *) {
            // Not `.interactive()`: its press bulge is fixed and too large; HeaderButtonStyle scales instead.
            glassEffect(.regular, in: shape)
        } else {
            background(.ultraThinMaterial, in: shape)
                .overlay(shape.stroke(AppColor.separator, lineWidth: 1 / UIScreen.main.scale))
        }
    }
}

/// The press style for header glass buttons: a slight swell and fade.
struct HeaderButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.6 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 1.05 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

private struct NavigationHeaderLayout: Layout {
    var spacing: CGFloat = AppSpacing.two
    var minHeight: CGFloat = 44
    var maxSideFraction: CGFloat = 0.4

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let height = subviews.map { $0.sizeThatFits(.unspecified).height }.max() ?? 0
        return CGSize(width: proposal.width ?? 0, height: max(minHeight, height))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let leading = subviews[0], title = subviews[1], trailing = subviews[2]
        let maxSide = bounds.width * maxSideFraction
        let leadingWidth = min(leading.sizeThatFits(.unspecified).width, maxSide)
        let trailingWidth = min(trailing.sizeThatFits(.unspecified).width, maxSide)

        leading.place(at: CGPoint(x: bounds.minX, y: bounds.midY), anchor: .leading,
                      proposal: ProposedViewSize(width: leadingWidth, height: bounds.height))
        trailing.place(at: CGPoint(x: bounds.maxX, y: bounds.midY), anchor: .trailing,
                       proposal: ProposedViewSize(width: trailingWidth, height: bounds.height))

        let titleIdeal = title.sizeThatFits(.unspecified).width
        let side = max(leadingWidth, trailingWidth)
        let centredRoom = max(0, bounds.width - 2 * (side + spacing))
        if titleIdeal <= centredRoom {
            title.place(at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center,
                        proposal: ProposedViewSize(width: titleIdeal, height: bounds.height))
        } else {
            let minX = bounds.minX + leadingWidth + (leadingWidth > 0 ? spacing : 0)
            let maxX = bounds.maxX - trailingWidth - (trailingWidth > 0 ? spacing : 0)
            let room = max(0, maxX - minX)
            let width = min(titleIdeal, room)
            let x = min(max(bounds.midX - width / 2, minX), maxX - width)
            title.place(at: CGPoint(x: x, y: bounds.midY), anchor: .leading,
                        proposal: ProposedViewSize(width: width, height: bounds.height))
        }
    }
}

nonisolated enum ScrollAwareHeaderMath {
    static func nextOffset(current: CGFloat, scrollY: CGFloat, previousScrollY: CGFloat, travel: CGFloat) -> CGFloat {
        if scrollY <= 0 { return 0 }
        let next = current - (scrollY - previousScrollY)
        return max(-travel, min(0, next))
    }
}

/// Keeps the edge swipe back working on a pushed page that hides the system navigation bar.
///
/// Hiding the bar disables the stack's `interactivePopGestureRecognizer`; this turns it back on
/// with a delegate that allows the swipe only when there is a page to go back to and no
/// transition is running. A swipe on a stack's root, or during a push, starts a pop UIKit cannot
/// finish and the stack stops taking touches.
struct InteractivePopEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> EnablerController { EnablerController() }
    func updateUIViewController(_ controller: EnablerController, context: Context) {}

    final class EnablerController: UIViewController {
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let navigation = navigationController,
                  let gesture = navigation.interactivePopGestureRecognizer else { return }
            gesture.isEnabled = true
            InteractivePopDelegate.shared.adopt(navigation)
            if gesture.delegate !== InteractivePopDelegate.shared {
                gesture.delegate = InteractivePopDelegate.shared
            }
        }
    }
}

extension View {
    /// The edge swipe back for a pushed page that hides the navigation bar on its own, without
    /// `AppScreen` (which applies it to every pushed page). Applying it twice is harmless.
    func appInteractivePop() -> some View {
        background(InteractivePopEnabler())
    }
}

/// One delegate for every stack's back swipe (an app may show several stacks, one per tab). It
/// decides for the stack whose gesture asks, never for the last one that adopted it.
private final class InteractivePopDelegate: NSObject, UIGestureRecognizerDelegate {
    @MainActor static let shared = InteractivePopDelegate()
    @MainActor private let navigations = NSHashTable<UINavigationController>.weakObjects()

    @MainActor func adopt(_ navigation: UINavigationController) {
        if !navigations.contains(navigation) { navigations.add(navigation) }
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        MainActor.assumeIsolated {
            guard let navigation = navigation(for: gestureRecognizer) else { return false }
            return navigation.viewControllers.count > 1 && navigation.transitionCoordinator == nil
        }
    }

    @MainActor private func navigation(for gestureRecognizer: UIGestureRecognizer) -> UINavigationController? {
        guard let view = gestureRecognizer.view else { return nil }
        // The back gesture sits on the navigation controller's own view.
        if let navigation = navigations.allObjects.first(where: { $0.interactivePopGestureRecognizer === gestureRecognizer }) {
            return navigation
        }
        return navigations.allObjects.first { $0.view === view }
    }
}
