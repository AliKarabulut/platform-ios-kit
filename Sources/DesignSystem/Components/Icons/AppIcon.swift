import SwiftUI

struct AppIcon: View {
    let systemName: String
    var size: CGFloat = 20
    var weight: Font.Weight = .regular

    var body: some View {
        Image(systemName: systemName)
            .resizable()
            .fontWeight(weight)
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
