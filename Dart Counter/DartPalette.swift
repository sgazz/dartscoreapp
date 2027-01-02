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
    var library = false
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                DartPalette.ink
                let useDSU = library && isTablet
                Image(useDSU ? "DSUBackdrop" : "AppBackdrop")
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height,
                           alignment: useDSU ? .bottom : .center)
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
        #if os(macOS)
        if prominent {
            buttonStyle(MacActionStyle())
        } else {
            buttonStyle(.bordered).controlSize(.large).font(.scoreBody)
        }
        #else
        if #available(iOS 26, macOS 26, visionOS 26, *) {
            if prominent { buttonStyle(.glassProminent) }
            else { buttonStyle(.glass).tint(.primary) }
        } else if prominent {
            buttonStyle(.borderedProminent)
        } else {
            buttonStyle(.bordered).tint(.primary)
        }
        #endif
    }

    func sportsScreen(library: Bool = false) -> some View {
        scrollContentBackground(.hidden)
            .background(AppBackground(library: library))
    }

    func sportsScore(_ style: Font.TextStyle = .largeTitle) -> some View {
        font(.system(style, design: .rounded, weight: .heavy))
            .monospacedDigit()
            .contentTransition(.numericText())
    }
}

// Keep platform text styles on mobile and use distance-readable labels on Mac.
extension Font {
    #if os(macOS)
    static var scoreNote: Font { .system(size: 15) }
    static var scoreDetail: Font { .system(size: 14) }
    static var scoreBody: Font { .system(size: 17) }
    static var scoreHeading: Font { .system(size: 20, weight: .semibold, design: .rounded) }
    #else
    @MainActor static var scoreNote: Font { isTablet ? .callout : .caption }
    @MainActor static var scoreDetail: Font { isTablet ? .subheadline : .caption2 }
    @MainActor static var scoreBody: Font { isTablet ? .body : .subheadline }
    @MainActor static var scoreHeading: Font { isTablet ? .system(.title3, design: .rounded, weight: .bold) : .headline }
    #endif
}

@MainActor func desktopSize(_ standard: CGFloat, mac: CGFloat) -> CGFloat {
    #if os(macOS)
    mac
    #else
    isTablet && standard >= 500 ? mac : standard
    #endif
}

// Keep both groups in a single native form on compact devices. On iPad,
// separate independent sections without changing the bindings or row actions.
struct MatchForm<Leading: View, Trailing: View>: View {
    let first: LocalizedStringKey
    let second: LocalizedStringKey
    var splitEnabled = true
    var stackInPortrait = true
    @ViewBuilder let leading: () -> Leading
    @ViewBuilder let trailing: () -> Trailing
    @Environment(\.dynamicTypeSize) private var type
    @State private var page = 0

    var body: some View {
        if isTablet {
            GeometryReader { proxy in
                if !splitEnabled || (stackInPortrait && proxy.size.height >= 880 && proxy.size.width < 840 && type <= .xLarge) {
                    Form {
                        leading()
                        trailing()
                    }
                } else if proxy.size.width >= 840 && type <= .xxLarge {
                    HStack(spacing: 0) {
                        Form { leading() }
                        Form { trailing() }
                    }
                    .frame(maxWidth: 1400)
                    .frame(maxWidth: .infinity)
                } else {
                    VStack(spacing: 0) {
                        Picker(selection: $page) {
                            Text(first).tag(0)
                            Text(second).tag(1)
                        } label: { Text(first) }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, 24)
                        .frame(minHeight: 48)
                        Form {
                            if page == 0 { leading() } else { trailing() }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .matchPresentation()
        } else {
            Form {
                leading()
                trailing()
            }
        }
    }
}

// A page is a slice of the original collection so editor bindings and
// deletion actions keep their original IDs even after resizing.
struct MatchPages<Content: View>: View {
    let count: Int
    let rowHeight: CGFloat
    @ViewBuilder let content: (Range<Int>) -> Content
    @State private var anchor = 0
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        if isTablet && !type.isAccessibilitySize {
            GeometryReader { proxy in
                let capacity = max(1, Int((proxy.size.height - 120) / rowHeight))
                let last = max(0, count - 1) / capacity
                let page = min(last, anchor / capacity)
                let start = page * capacity
                VStack(spacing: 0) {
                    content(start..<min(count, start + capacity))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    if last > 0 {
                        HStack(spacing: 24) {
                            Button { anchor = start - capacity } label: {
                                Label("Nazad", systemImage: "chevron.backward")
                                    .frame(minHeight: 44)
                            }.disabled(page == 0)
                            Text(verbatim: "\(page + 1) / \(last + 1)").monospacedDigit()
                            Button { anchor = start + capacity } label: {
                                Image(systemName: "chevron.forward").frame(width: 44, height: 44)
                            }.accessibilityLabel(Text("Sledeća stranica")).disabled(page == last)
                        }
                        .font(.headline).buttonStyle(.bordered)
                        .padding(.bottom, 4)
                    }
                }
            }
        } else {
            content(0..<count)
        }
    }
}

extension View {
    @ViewBuilder func matchPresentation() -> some View {
        #if os(iOS)
        if isTablet {
            navigationBarTitleDisplayMode(.inline)
                .environment(\.defaultMinListRowHeight, 44)
                .scrollBounceBehavior(.basedOnSize)
                .font(.system(.body, design: .rounded, weight: .medium))
        } else { self }
        #else
        self
        #endif
    }
}

private struct MatchPicker: ViewModifier {
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.horizontalSizeClass) private var width

    func body(content: Content) -> some View {
        if isTablet && (type.isAccessibilitySize || width == .compact) {
            content.pickerStyle(.menu).controlSize(.large).frame(minHeight: 44)
        } else {
            content.pickerStyle(.segmented)
        }
    }
}

extension View {
    func matchPicker() -> some View { modifier(MatchPicker()) }
}
