import SwiftUI

struct DropdownMenuItem: Identifiable {
    let id: String
    let title: String
    var systemImage: String?
    var isDestructive = false
    var isSelected = false
    var isDisabled = false
    /// A stable UI-test identifier (`word.menu.share`); never shown or spoken.
    var identifier: String?
    let action: @MainActor () -> Void
}

struct DropdownMenu<Trigger: View>: View {
    let items: [DropdownMenuItem]
    let accessibilityLabel: String
    var matchesTriggerWidth = false
    @ViewBuilder let trigger: () -> Trigger

    @ObservedObject private var center = DropdownMenuCenter.shared
    @State private var id = UUID()
    /// A reference, not a value: the trigger's frame changes while a pushed page slides in, and
    /// re-rendering the header for each change makes its glass back button jump in from the corner.
    @State private var triggerFrame = TriggerFrame()

    init(
        items: [DropdownMenuItem],
        accessibilityLabel: String,
        matchesTriggerWidth: Bool = false,
        @ViewBuilder trigger: @escaping () -> Trigger
    ) {
        self.items = items
        self.accessibilityLabel = accessibilityLabel
        self.matchesTriggerWidth = matchesTriggerWidth
        self.trigger = trigger
    }

    var body: some View {
        Button {
            AppHaptics.play()
            if center.menu?.id == id {
                center.dismiss()
            } else {
                center.present(.init(id: id, items: items, anchor: triggerFrame.frame, matchesTriggerWidth: matchesTriggerWidth))
            }
        } label: {
            trigger()
        }
        .buttonStyle(FadeButtonStyle(pressedOpacity: 1))
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { triggerFrame.frame = proxy.frame(in: .global) }
                    .onChange(of: proxy.frame(in: .global)) { triggerFrame.frame = $0 }
            }
        }
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(isOpen ? Text("Expanded") : Text(""))
        .onChange(of: itemsSignature) { _ in
            if isOpen {
                center.update(.init(id: id, items: items, anchor: triggerFrame.frame, matchesTriggerWidth: matchesTriggerWidth))
            }
        }
        .onDisappear { if isOpen { center.dismiss() } }
    }

    private var isOpen: Bool { center.menu?.id == id }

    private var itemsSignature: [String] {
        items.map { "\($0.id)|\($0.title)|\($0.isSelected)|\($0.isDisabled)" }
    }
}

private final class TriggerFrame {
    var frame: CGRect = .zero
}

@MainActor
final class DropdownMenuCenter: ObservableObject {
    static let shared = DropdownMenuCenter()

    struct Menu {
        let id: UUID
        let items: [DropdownMenuItem]
        let anchor: CGRect
        let matchesTriggerWidth: Bool
    }

    @Published private(set) var menu: Menu?

    private init() {}

    func present(_ menu: Menu) {
        withAnimation(.easeOut(duration: 0.18)) { self.menu = menu }
    }

    func update(_ menu: Menu) {
        guard self.menu?.id == menu.id else { return }
        self.menu = menu
    }

    func dismiss() {
        withAnimation(.easeIn(duration: 0.14)) { menu = nil }
    }

    func select(_ item: DropdownMenuItem) {
        guard !item.isDisabled else { return }
        dismiss()
        DispatchQueue.main.async { item.action() }
    }
}

nonisolated enum DropdownMenuGeometry {
    static let minimumWidth: CGFloat = 224
    static let margin: CGFloat = 12
    static let itemHeight: CGFloat = 48

    struct Placement: Equatable {
        let top: CGFloat
        let right: CGFloat
        let left: CGFloat
        let width: CGFloat
    }

    static func placement(
        anchor: CGRect,
        screen: CGSize,
        itemCount: Int,
        safeArea: EdgeInsets
    ) -> Placement {
        let menuHeight = max(CGFloat(itemCount) * itemHeight, itemHeight)
        let safeTop = max(margin, safeArea.top)
        let safeRight = max(margin, safeArea.trailing)
        let safeBottom = max(margin, safeArea.bottom)
        let safeLeft = max(margin, safeArea.leading)
        let below = anchor.maxY + AppSpacing.two
        let top = below + menuHeight <= screen.height - safeBottom
            ? below
            : max(safeTop, anchor.minY - menuHeight - AppSpacing.two)
        let right = min(
            max(safeRight, screen.width - anchor.maxX),
            max(safeRight, screen.width - minimumWidth - safeLeft)
        )
        let left = max(safeLeft, anchor.minX)
        return Placement(
            top: max(safeTop, min(top, screen.height - safeBottom - menuHeight)),
            right: right,
            left: left,
            width: min(anchor.width, screen.width - left - safeRight)
        )
    }
}

struct DropdownMenuLayer: View {
    let menu: DropdownMenuCenter.Menu
    let safeArea: EdgeInsets
    let size: CGSize

    @ObservedObject private var center = DropdownMenuCenter.shared
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        let placement = DropdownMenuGeometry.placement(
            anchor: menu.anchor, screen: size, itemCount: menu.items.count, safeArea: safeArea
        )
        ZStack(alignment: menu.matchesTriggerWidth ? .topLeading : .topTrailing) {
            Color.black.opacity(colorScheme == .dark ? 0.4 : 0.14)
                .contentShape(Rectangle())
                .onTapGesture { center.dismiss() }
                .accessibilityLabel(AppOverlayStrings.close)
                .accessibilityAddTraits(.isButton)
                .transition(.opacity)

            list
                .environment(\.layoutDirection, direction)
                .frame(width: menu.matchesTriggerWidth ? placement.width : nil)
                .padding(.top, placement.top)
                .padding(menu.matchesTriggerWidth ? .leading : .trailing,
                         menu.matchesTriggerWidth ? placement.left : placement.right)
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
        }
        .frame(width: size.width, height: size.height)
        // Positions are screen coordinates: the layer does not mirror them.
        .environment(\.layoutDirection, .leftToRight)
    }

    private var list: some View {
        VStack(spacing: 0) {
            ForEach(Array(menu.items.enumerated()), id: \.element.id) { index, item in
                DropdownMenuRow(item: item, showsSeparator: index > 0) { center.select(item) }
            }
        }
        .frame(minWidth: menu.matchesTriggerWidth ? nil : DropdownMenuGeometry.minimumWidth, alignment: .leading)
        .fixedSize(horizontal: !menu.matchesTriggerWidth, vertical: true)
        .background(AppColor.surfaceRaised, in: RoundedRectangle(cornerRadius: AppRadius.modal))
        .clipShape(RoundedRectangle(cornerRadius: AppRadius.modal))
        .overlay {
            RoundedRectangle(cornerRadius: AppRadius.modal)
                .stroke(AppColor.separator, lineWidth: 1 / UIScreen.main.scale)
        }
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.42 : 0.18), radius: 18, y: 8)
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityIdentifier("dropdown.menu")
    }
}

private struct DropdownMenuRow: View {
    let item: DropdownMenuItem
    let showsSeparator: Bool
    let onSelect: @MainActor () -> Void

    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        Button {
            AppHaptics.play(.selection)
            onSelect()
        } label: {
            HStack(spacing: AppSpacing.three) {
                if let systemImage = item.systemImage {
                    AppIcon(systemName: systemImage, size: 20)
                        .foregroundStyle(tint)
                }
                Text(item.title)
                    .appText(AppType.subhead)
                    .foregroundStyle(tint)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if item.isSelected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(AppColor.accent)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, AppSpacing.four)
            .frame(minHeight: DropdownMenuGeometry.itemHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(DropdownRowStyle())
        .disabled(item.isDisabled)
        .opacity(item.isDisabled ? 0.4 : 1)
        .overlay(alignment: .top) {
            if showsSeparator {
                Rectangle().fill(AppColor.separator).frame(height: 1 / UIScreen.main.scale)
            }
        }
        .accessibilityAddTraits(item.isSelected ? .isSelected : [])
        .accessibilityIdentifier(item.identifier ?? "dropdown.item.\(item.id)")
    }

    private var tint: Color { item.isDestructive ? AppColor.danger : AppColor.text }
}

private struct DropdownRowStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? AppColor.fillSecondary : Color.clear)
    }
}
