import SwiftUI

extension View {
    @MainActor @ViewBuilder
    func gameResult<Actions: View>(
        _ title: Text, isPresented: Binding<Bool>, message: Text? = nil,
        @ViewBuilder panel: @escaping () -> GameResultPanel,
        @ViewBuilder actions: @escaping () -> Actions
    ) -> some View {
        #if os(iOS)
        if isTablet {
            fullScreenCover(isPresented: isPresented) {
                panel()
                    .interactiveDismissDisabled()
                    .presentationBackground(.clear)
            }
        } else {
            alert(title, isPresented: isPresented, actions: actions) { message }
        }
        #else
        alert(title, isPresented: isPresented, actions: actions) { message }
        #endif
    }

    func modeResult(_ mode: LocalizedStringKey, names: [String], scores: [Int],
                    winner: Int?, presented: Binding<Bool>, metric: LocalizedStringKey = "Rezultat",
                    reset: @escaping () -> Void) -> some View {
        let name = winner.map { names[$0] } ?? ""
        return gameResult(Text("Pobednik: \(name)"), isPresented: presented) {
            GameResultPanel(category: Text(mode), status: "Pobednik", headline: Text(name), metric: metric,
                            value: winner.map { String(scores[$0]) } ?? "—",
                            primary: "Nova igra", proceed: reset)
        } actions: {
            Button("Nova igra", action: reset)
        }
    }
}

struct GameResultPanel: View {
    let category: Text
    var status: LocalizedStringKey?
    let headline: Text
    var metric: LocalizedStringKey?
    var value = ""
    var players: [Player] = []
    var winner: Int?
    let primary: LocalizedStringKey
    let proceed: () -> Void
    var close: (() -> Void)?
    var isFinal = true
    @Environment(\.dynamicTypeSize) private var type
    @ScaledMetric(relativeTo: .largeTitle) private var titleSize: CGFloat = 58

    var body: some View {
        GeometryReader { proxy in
            let compact = proxy.size.height < 660 || proxy.size.width < 540
            let gap: CGFloat = compact ? 8 : 22
            ScrollView {
                VStack(spacing: gap) {
                    HStack {
                        Image(systemName: "trophy.fill").accessibilityHidden(true)
                        category.textCase(.uppercase)
                    }
                    .font(.title2.bold()).foregroundStyle(DartPalette.cream)
                    if let status { Text(status).font(.headline).foregroundStyle(DartPalette.cream) }
                    headline
                        .font(.system(size: compact ? titleSize * 0.72 : titleSize, weight: .heavy, design: .rounded))
                        .accessibilityAddTraits(.isHeader)
                    if let metric {
                        VStack(spacing: 2) {
                            Text(value).font(.system(size: titleSize, weight: .black, design: .rounded))
                                .foregroundStyle(DartPalette.cream)
                            Text(metric).font(.title3.bold())
                        }
                        .accessibilityElement(children: .combine)
                    }
                    if !players.isEmpty { standings(compact: compact, stacked: type.isAccessibilitySize) }
                    let vertical = type.isAccessibilitySize || proxy.size.width < 560
                    let layout = vertical ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))
                    layout {
                        Button(action: proceed) {
                            Label(primary, systemImage: !isFinal ? "arrow.right" : "arrow.clockwise")
                                .frame(maxWidth: .infinity, minHeight: compact ? 48 : 62)
                        }.tint(DartPalette.darkGreen)
                        if let close {
                            Button(action: close) {
                                Text("Nova partija").frame(maxWidth: .infinity, minHeight: compact ? 48 : 62)
                            }.tint(Color(white: 0.25))
                        }
                    }
                    .buttonStyle(.borderedProminent).font(.title2.bold())
                }
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
                .padding(compact ? 16 : 32)
                .frame(maxWidth: players.isEmpty ? 610 : 820)
                .background(LinearGradient(colors: [Color(white: 0.16), DartPalette.charcoal], startPoint: .top, endPoint: .bottom),
                            in: RoundedRectangle(cornerRadius: 30))
                .overlay { RoundedRectangle(cornerRadius: 30).strokeBorder(DartPalette.gold.opacity(0.65), lineWidth: 2) }
                .padding(compact ? 10 : 24)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color.black.opacity(0.74).ignoresSafeArea())
        .environment(\.colorScheme, .dark)
    }

    private func standings(compact: Bool, stacked: Bool) -> some View {
        Grid(horizontalSpacing: compact ? 8 : 16, verticalSpacing: compact ? 6 : 10) {
            if !stacked {
                GridRow {
                    Text("Igrač").gridColumnAlignment(.leading)
                    Text("Setovi")
                    Text("Legovi")
                    Text("Prosek")
                }.font(.headline).foregroundStyle(DartPalette.cream)
            }
            ForEach(players.indices, id: \.self) { index in
                let player = players[index]
                let average = String(format: "%.1f", player.threeDartAverage)
                let name = Text(player.name).frame(maxWidth: .infinity, alignment: .leading)
                    .multilineTextAlignment(.leading)
                if stacked {
                    VStack(alignment: .leading) {
                        name
                        LabeledContent("Setovi", value: String(player.setCount))
                        LabeledContent("Legovi", value: String(player.legs))
                        LabeledContent("Prosek", value: average)
                    }.accessibilityElement(children: .combine)
                } else {
                    GridRow {
                        name
                        Text(String(player.setCount)).accessibilityLabel("Setovi").accessibilityValue(String(player.setCount))
                        Text(String(player.legs)).accessibilityLabel("Legovi").accessibilityValue(String(player.legs))
                        Text(average).accessibilityLabel("Prosek").accessibilityValue(String(average))
                    }
                    .foregroundStyle(index == winner ? DartPalette.cream : .white)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .font((compact ? Font.headline : Font.title2).bold().monospacedDigit())
        .padding(compact ? 8 : 14)
        .background(.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 16))
    }
}
