import SwiftUI

/// Points the reader at the control that unlocks something they just tried to use: dims the
/// screen, cuts a hole around the target (a `productTourTarget`) and plays the tour's tap hint
/// on it. Tapping the hole runs `onTargetTap`; tapping anywhere else closes it.
@MainActor
final class SpotlightHintCenter: ObservableObject {
    static let shared = SpotlightHintCenter()

    struct Hint: Identifiable {
        let id = UUID()
        let frame: ProductTourFrame
        let message: String
        let onTargetTap: (@MainActor () -> Void)?
    }

    @Published private(set) var hint: Hint?

    private let targets: ProductTourTargets
    private var presentationID = UUID()

    init(targets: ProductTourTargets = .shared) {
        self.targets = targets
    }

    func present(
        target: ProductTourTargetID,
        message: String,
        onTargetTap: (@MainActor () -> Void)? = nil
    ) {
        let presentationID = UUID()
        self.presentationID = presentationID
        Task {
            guard let frame = await targets.measure(target),
                  presentationID == self.presentationID,
                  let bounds = Self.screenBounds,
                  bounds.intersects(frame.rect)
            else { return }
            AppHaptics.play(.warning)
            withAnimation(.easeOut(duration: 0.2)) {
                hint = Hint(frame: frame, message: message, onTargetTap: onTargetTap)
            }
            UIAccessibility.post(notification: .announcement, argument: message)
        }
    }

    func dismiss() {
        presentationID = UUID()
        withAnimation(.easeIn(duration: 0.16)) { hint = nil }
    }

    fileprivate func tapTarget() {
        let action = hint?.onTargetTap
        dismiss()
        action?()
    }

    private static var screenBounds: CGRect? {
        UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.screen.bounds }
            .first
    }
}

/// Drawn in `AppOverlayWindow`, in window coordinates.
struct SpotlightHintLayer: View {
    let hint: SpotlightHintCenter.Hint
    let size: CGSize
    let safeArea: EdgeInsets
    var center: SpotlightHintCenter = .shared

    private static let padding: CGFloat = 6
    private static let estimatedBubbleHeight: CGFloat = 96

    var body: some View {
        let hole = hint.frame.rect.insetBy(dx: -Self.padding, dy: -Self.padding)
        let radius = min(hint.frame.radius, min(hint.frame.rect.width, hint.frame.rect.height) / 2) + Self.padding
        ZStack(alignment: .topLeading) {
            SpotlightDimShape(hole: hole, radius: radius)
                .fill(Color.black.opacity(0.55), style: FillStyle(eoFill: true))
                .contentShape(Rectangle())
                .onTapGesture { center.dismiss() }
                .accessibilityLabel(AppOverlayStrings.close)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { center.dismiss() }
                .accessibilityIdentifier("spotlight.dismiss")

            Button {
                AppHaptics.play(.selection)
                center.tapTarget()
            } label: {
                RoundedRectangle(cornerRadius: radius, style: .circular)
                    .strokeBorder(AppColor.accent, lineWidth: 2)
                    .frame(width: hole.width, height: hole.height)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .offset(x: hole.minX, y: hole.minY)
            .accessibilityLabel(hint.message)
            .accessibilityIdentifier("spotlight.target")

            ProductTourSingleTapHint(frame: hint.frame, color: AppColor.accent)

            bubble(hole: hole)
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
        .transition(.opacity)
    }

    private func bubble(hole: CGRect) -> some View {
        let width = min(size.width - AppSpacing.four * 2, 420)
        let spacing = AppSpacing.three + AppSpacing.six
        let below = hole.maxY + spacing
        let fitsBelow = below + Self.estimatedBubbleHeight <= size.height - safeArea.bottom
        return Text(hint.message)
            .appText(AppType.subhead, lineHeight: 21)
            .foregroundStyle(AppColor.text)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(AppSpacing.four)
            .frame(width: width)
            .background(AppColor.surface, in: RoundedRectangle(cornerRadius: AppRadius.cardLarge, style: .continuous))
            .shadow(color: .black.opacity(0.18), radius: 24, y: 8)
            .padding(.top, fitsBelow ? below : 0)
            .padding(.bottom, fitsBelow ? 0 : size.height - hole.minY + AppSpacing.three)
            .frame(width: size.width, height: size.height, alignment: fitsBelow ? .top : .bottom)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

private nonisolated struct SpotlightDimShape: Shape {
    var hole: CGRect
    var radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path(rect)
        let corner = min(radius, hole.width / 2, hole.height / 2)
        path.addRoundedRect(in: hole, cornerSize: CGSize(width: corner, height: corner), style: .circular)
        return path
    }
}
