import SwiftUI

struct SpeakButton: View {
    enum Size {
        case large, regular, small

        var box: CGFloat {
            switch self {
            case .large: 60
            case .regular: 48
            case .small: 32
            }
        }

        var icon: CGFloat {
            switch self {
            case .large: 24
            case .regular: 20
            case .small: 14
            }
        }
    }

    let isPlaying: Bool
    var isLoading = false
    var size: Size = .regular
    var isDisabled = false
    let playLabel: String
    let stopLabel: String
    var loadingLabel: String = ""
    let action: @MainActor () -> Void

    var body: some View {
        Button {
            AppHaptics.play(.selection)
            action()
        } label: {
            SpeakButtonFace(isPlaying: isPlaying, isLoading: isLoading, size: size)
                .contentShape(Rectangle().inset(by: -max(0, (AppLayout.minimumTouchTarget - size.box) / 2)))
        }
        .buttonStyle(FadeButtonStyle(pressedOpacity: 0.7))
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.38 : 1)
        .accessibilityLabel(isPlaying ? stopLabel : playLabel)
        .accessibilityValue(isLoading ? loadingLabel : "")
        .accessibilityAddTraits(isPlaying ? .isSelected : [])
    }
}

struct SpeakButtonFace: View {
    let isPlaying: Bool
    var isLoading = false
    var size: SpeakButton.Size = .regular

    var body: some View {
        ZStack {
            Circle().fill(AppColor.accentSoft)
            if isLoading {
                ProgressView().tint(AppColor.accent)
            } else {
                Image(systemName: isPlaying ? "stop.fill" : "speaker.wave.2.fill")
                    .font(.system(size: size.icon))
                    .foregroundStyle(AppColor.accent)
            }
        }
        .frame(width: size.box, height: size.box)
        .accessibilityHidden(true)
    }
}
