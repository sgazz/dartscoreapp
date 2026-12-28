import SwiftUI

enum DartPalette {
    static let red = Color(red: 0.91, green: 0.12, blue: 0.25)
    static let darkRed = Color(red: 0.48, green: 0.015, blue: 0.02)
    static let green = Color(red: 0.04, green: 0.67, blue: 0.43)
    static let darkGreen = Color(red: 0.00, green: 0.27, blue: 0.12)
    static let cream = Color(red: 0.94, green: 0.82, blue: 0.64)
    static let gold = Color(red: 0.82, green: 0.63, blue: 0.34)
    static let ink = Color(red: 0.018, green: 0.018, blue: 0.02)
    static let charcoal = Color(red: 0.075, green: 0.075, blue: 0.08)
    static let offWhite = Color(red: 0.97, green: 0.95, blue: 0.90)
}

struct AppBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                DartPalette.ink
                Image("AppBackdrop")
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
                if colorScheme == .dark {
                    Color.black.opacity(geometry.size.width > geometry.size.height ? 0.40 : 0.25)
                } else {
                    Color.white.opacity(0.88)
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    func sportsSurface(radius: CGFloat = 20) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius)
        return background(.thinMaterial, in: shape)
            .overlay {
                shape.strokeBorder(.primary.opacity(0.10))
                    .allowsHitTesting(false)
            }
    }

    @ViewBuilder
    func sportsButton(prominent: Bool = false) -> some View {
        if #available(iOS 26, macOS 26, visionOS 26, *) {
            if prominent { buttonStyle(.glassProminent) }
            else { buttonStyle(.glass).tint(.primary) }
        } else if prominent {
            buttonStyle(.borderedProminent)
        } else {
            buttonStyle(.bordered).tint(.primary)
        }
    }

    func sportsScreen() -> some View {
        scrollContentBackground(.hidden)
            .background(AppBackground())
    }

    func sportsScore(_ style: Font.TextStyle = .largeTitle) -> some View {
        font(.system(style, design: .rounded, weight: .heavy))
            .monospacedDigit()
            .contentTransition(.numericText())
    }
}
