import SwiftUI

enum WatchPalette {
    static let red = Color(red: 0.91, green: 0.12, blue: 0.25)
    static let green = Color(red: 0.04, green: 0.67, blue: 0.43)
    static var background: some View {
        GeometryReader { geometry in
            Image("AppBackdrop")
                .resizable().scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height)
                .clipped()
                .overlay(Color.black.opacity(0.55))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    static func sendStyle<B: View>(_ button: B) -> some View {
        if #available(watchOS 26, *) {
            button.buttonStyle(.glassProminent).tint(green)
        } else {
            button.buttonStyle(.borderedProminent).tint(green)
        }
    }
}
