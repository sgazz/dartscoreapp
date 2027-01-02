import SwiftUI

// Shared by iPad and macOS. A small split window can scroll instead of shrinking the controls.
struct ModeBoard<Content: View>: View {
    var minimumHeight: CGFloat = 520
    @ViewBuilder let content: (CGFloat) -> Content
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    var body: some View {
        GeometryReader { proxy in
            let height = max(isTablet ? minimumHeight * max(1, scale) : 560, proxy.size.height)
            let base = max(isTablet ? 0.82 : 0.78, proxy.size.width / (isTablet ? 690 : 850))
            let unit = min(height / 720, base * (isTablet ? max(1, scale) : 1), 2.2)
            ScrollView {
                VStack(spacing: 12 * unit) { content(unit) }
                    .padding(16 * unit)
                    .frame(width: proxy.size.width, height: height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

struct BoardKeyStyle: ButtonStyle {
    var height: CGFloat
    var tint: Color = neutral
    var size: CGFloat = 26

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: size, weight: .bold, design: .rounded))
            .lineLimit(1).minimumScaleFactor(0.48)
            .padding(.horizontal, isTablet ? 4 : 8)
            .frame(maxWidth: .infinity)
            .frame(height: isTablet ? max(44, height) : height)
            .foregroundStyle(.white)
            .background(tint, in: RoundedRectangle(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(.white.opacity(0.16)))
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}

private let neutral = Color(red: 0.14, green: 0.18, blue: 0.22)
private let go = Color(red: 0.015, green: 0.43, blue: 0.29)
private let miss = Color(red: 0.64, green: 0.07, blue: 0.17)

private extension View {
    func panel(_ active: Bool = false) -> some View {
        foregroundStyle(.white)
            .background(active ? Color(red: 0.29, green: 0.055, blue: 0.105) : Color(red: 0.068, green: 0.09, blue: 0.12),
                        in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).strokeBorder(active ? DartPalette.red : .white.opacity(0.13), lineWidth: active ? 3 : 1))
    }

    func boardText(_ size: CGFloat) -> some View {
        font(.system(size: size, weight: .bold, design: .rounded))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.4)
    }
}

private struct BoardHeading: View {
    let title: String
    let detail: String
    let u: CGFloat
    let reset: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Text(LocalizedStringKey(title)).boardText(30*u)
            Spacer(minLength: 0)
            Text(verbatim: detail).boardText(23*u).foregroundStyle(.secondary)
            Button("Nova igra", action: reset)
                .buttonStyle(BoardKeyStyle(height: 54*u, size: 21*u))
                .frame(width: 145*u)
        }
    }
}

private struct PlayerTile: View {
    let name: String
    let score: Int
    let active: Bool
    let u: CGFloat
    var digitSize: CGFloat? = nil
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                if active {
                    Image(systemName: "play.fill").foregroundStyle(DartPalette.red)
                        .accessibilityLabel("Na potezu")
                }
                Text(verbatim: name).boardText(31*u)
            }
            .padding(.horizontal, 6).padding(.top, 8*u)
            Text(verbatim: String(score)).boardText(digitSize ?? 154*u)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .panel(active)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

private struct PlayerTiles: View {
    let names: [String]
    let scores: [Int]
    let active: Int
    let u: CGFloat
    var body: some View {
        GeometryReader { proxy in
            let split = names.count > 2 && proxy.size.width < 840 && proxy.size.height > 280
            let columns = split ? 2 : names.count
            let rows = split ? 2 : 1
            let tileWidth = (proxy.size.width - CGFloat(columns - 1)*10) / CGFloat(columns)
            let digits = max(2, String(scores.max() ?? 0).count)
            let size = min(170*u, tileWidth * 1.32 / CGFloat(digits))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: columns), spacing: 10) {
                ForEach(names.indices, id: \.self) { i in
                    PlayerTile(name: names[i], score: scores[i], active: i == active, u: u, digitSize: size)
                        .frame(height: max(1, (proxy.size.height - CGFloat(rows - 1)*10) / CGFloat(rows)))
                }
            }
        }
    }
}

struct ModeSegments: View {
    let labels: [String]
    @Binding var choice: Int
    var offset = 0
    var height: CGFloat = 56
    var body: some View {
        HStack(spacing: 8) {
            ForEach(labels.indices, id: \.self) { i in
                let selected = choice == i + offset
                Button { choice = i + offset } label: {
                    HStack(spacing: 4) {
                        if selected { Image(systemName: "checkmark") }
                        Text(LocalizedStringKey(labels[i]))
                    }
                }
                .buttonStyle(BoardKeyStyle(height: height, tint: selected ? go : neutral, size: height*0.4))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

struct HighscoreBoard: View {
    @Environment(\.horizontalSizeClass) private var widthClass
    private func presets(_ u: CGFloat) -> some View {
        ForEach([0, 26, 45, 60, 85, 100, 140, 180], id: \.self) { value in
            Button(String(value)) { store.value = Double(value) }
                .buttonStyle(BoardKeyStyle(height: 58*u, tint: Int(store.value) == value ? go : neutral, size: 25*u))
                .accessibilityAddTraits(Int(store.value) == value ? .isSelected : [])
        }
    }

    @ObservedObject var store: HighscoreStore
    let reset: () -> Void

    var body: some View {
        ModeBoard { u in
            BoardHeading(title: "HIGHSCORE", detail: String(localized: "RUNDA \(store.round) / \(store.rounds)"), u: u, reset: reset)
            PlayerTiles(names: store.names, scores: store.scores, active: store.active, u: u)
            HStack(spacing: 14*u) {
                Button { store.value = max(0, store.value - 1) } label: { Image(systemName: "minus") }
                    .accessibilityLabel("−1")
                Text(verbatim: String(Int(store.value))).boardText(100*u).frame(maxWidth: 210*u)
                Button { store.value = min(180, store.value + 1) } label: { Image(systemName: "plus") }
                    .accessibilityLabel("+1")
            }
            .buttonStyle(BoardKeyStyle(height: 84*u, size: 36*u))
            .frame(height: 114*u)
            Slider(value: $store.value, in: 0...180, step: 1)
                .tint(DartPalette.red).controlSize(.large).accessibilityLabel("Rezultat runde")
            if isTablet {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: widthClass == .compact ? 4 : 8), spacing: 6) {
                    presets(u)
                }
            } else {
                HStack { presets(u) }
            }
            Button { store.submit() } label: {
                Label("Potvrdi rundu", systemImage: "checkmark.circle.fill")
            }.buttonStyle(BoardKeyStyle(height: 92*u, tint: go, size: 34*u))
        }
    }
}

struct ShanghaiBoard: View {
    @ObservedObject var store: ShanghaiStore
    let reset: () -> Void
    var body: some View {
        ModeBoard { u in
            BoardHeading(title: "SHANGHAI", detail: String(localized: "Strelica \(min(3, store.darts + 1)) od 3"), u: u, reset: reset)
            PlayerTiles(names: store.names, scores: store.scores, active: store.active, u: u)
            HStack(spacing: 18*u) {
                Text("CILJ").boardText(31*u).foregroundStyle(.secondary)
                Text(verbatim: String(store.target)).boardText(142*u)
            }.frame(height: 160*u)
            Text("Shanghai = Single + Double + Triple u istoj rundi").boardText(20*u).foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Button("Miss") { store.hit(0) }.buttonStyle(BoardKeyStyle(height: 106*u, tint: miss, size: 31*u))
                ForEach(1...3, id: \.self) { n in
                    Button { store.hit(n) } label: {
                        VStack(spacing: 2) {
                            Text(LocalizedStringKey(["Single", "Double", "Triple"][n-1]))
                            Text(verbatim: (store.hits.contains(n) ? "✓ " : "") + "+" + String(n * store.target))
                                .font(.system(size: 23*u, weight: .heavy))
                        }
                    }.buttonStyle(BoardKeyStyle(height: 106*u, tint: store.hits.contains(n) ? go : neutral, size: 29*u))
                }
            }
        }
    }
}

struct CricketBoard: View {
    @ObservedObject var store: CricketStore
    @Binding var multiplier: Int
    let reset: () -> Void

    var body: some View {
        ModeBoard(minimumHeight: 620) { u in
            BoardHeading(title: "CRICKET", detail: String(localized: "Strelica \(store.dartsInTurn + 1) od 3"), u: u, reset: reset)
            GeometryReader { proxy in
                let width = min(122*u, proxy.size.width*0.21)
                let scoreHeight = max(74, min(proxy.size.height * 0.26, proxy.size.height - 7*50))
                let rowHeight = (proxy.size.height - scoreHeight) / 7 - 6
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        Text("CILJ").boardText(20*u).frame(width: width)
                        ForEach(store.names.indices, id: \.self) { i in
                            PlayerTile(name: store.names[i], score: store.scores[i], active: i == store.active, u: u*0.8)
                        }
                    }.frame(height: scoreHeight)
                    ForEach(CricketStore.targets, id: \.self) { number in
                        Button { store.hit(number, multiplier: number == 25 ? min(2, multiplier) : multiplier) } label: {
                            HStack(spacing: 8) {
                                Text(verbatim: number == 25 ? "BULL" : String(number))
                                    .boardText(min(rowHeight*0.74, 40*u))
                                    .frame(width: width, height: rowHeight)
                                    .background(go, in: RoundedRectangle(cornerRadius: 10))
                                ForEach(store.names.indices, id: \.self) { i in
                                    let marks = min(3, store.marks[i][number, default: 0])
                                    Text(verbatim: ["—", "/", "×", "⊗"][marks])
                                        .accessibilityLabel(Text(verbatim: "\(store.names[i]), \(marks) / 3"))
                                        .boardText(min(rowHeight*0.82, 48*u))
                                        .foregroundStyle(marks == 3 ? Color.mint : marks > 0 ? .white : .white.opacity(0.35))
                                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                                        .background(i == store.active ? DartPalette.darkRed.opacity(0.64) : Color.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 10))
                                }
                            }
                            .foregroundStyle(.white)
                            .frame(height: rowHeight)
                            .background(DartPalette.charcoal, in: RoundedRectangle(cornerRadius: 10))
                            .contentShape(Rectangle())
                        }.buttonStyle(.plain)
                    }
                }
            }
            ModeSegments(labels: ["Single","Double","Triple"], choice: $multiplier, offset: 1, height: 58*u)
            HStack(spacing: 14) {
                Menu {
                    Button("Bez cilja") { store.aim = nil }
                    ForEach(CricketStore.targets, id: \.self) { n in
                        Button(n == 25 ? "Bull" : String(n)) { store.aim = n }
                    }
                } label: {
                    Label(store.aim.map { $0 == 25 ? "Bull" : String($0) } ?? String(localized: "Bez cilja"), systemImage: "scope")
                        .boardText(24*u).frame(maxWidth: .infinity).frame(height: 60*u).panel()
                }
                .menuStyle(.button).buttonStyle(.plain)
                .accessibilityLabel("Cilj sledeće strelice")
                Button("Miss") { store.miss() }.buttonStyle(BoardKeyStyle(height: 60*u, tint: miss, size: 27*u))
            }
        }
    }
}

struct KillerBoard: View {
    @ObservedObject var store: KillerStore
    let reset: () -> Void
    var body: some View {
        ModeBoard { u in
            BoardHeading(title: "KILLER", detail: String(localized: "Strelica \(store.darts + 1) od 3"), u: u, reset: reset)
            GeometryReader { proxy in
                let rows = store.names.count > 2 || proxy.size.width < 540 ? 2 : 1
                let columns = (store.names.count + rows - 1) / rows
                let h = (proxy.size.height - CGFloat(rows-1)*12)/CGFloat(rows)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns), spacing: 12) {
                    ForEach(store.names.indices, id: \.self) { i in
                        target(i, u: u, height: h)
                    }
                }
            }
            ModeSegments(labels: ["Single","Double","Triple"], choice: $store.multiplier, offset: 1, height: 74*u)
            Button("Miss") { store.hit(player: nil) }.buttonStyle(BoardKeyStyle(height: 74*u, tint: miss, size: 30*u))
        }
    }

    private func target(_ i: Int, u: CGFloat, height: CGFloat) -> some View {
        Button { store.hit(player: i) } label: {
            VStack(spacing: 3) {
                Text(verbatim: (store.active == i ? "▶ " : "") + store.names[i]).boardText(min(height*0.15, 38*u))
                Text(verbatim: String(store.numbers[i])).boardText(min(height*0.53, 180*u))
                HStack {
                    Text(store.marks[i] == 3 ? "KILLER" : "Oznake: \(store.marks[i])/3")
                        .boardText(min(height*0.12, 26*u))
                    Text(verbatim: String(repeating: "♥", count: store.lives[i]))
                        .boardText(min(height*0.14, 34*u)).foregroundStyle(.pink)
                }
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity).frame(height: height)
            .panel(store.active == i)
            .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(store.lives[i] == 0).opacity(store.lives[i] == 0 ? 0.35 : 1)
    }
}

struct PracticeBoard: View {
    let title: String
    let value: String
    let subtitle: String
    let detail: String
    var finished = false
    var checkout = false
    let record: (Bool) -> Void
    let reset: () -> Void

    var body: some View {
        ModeBoard(minimumHeight: 360) { u in
            HStack {
                Text(LocalizedStringKey(title)).boardText(30*u)
                Spacer()
                Button(checkout ? "Novi zadatak" : "Reset", action: reset)
                    .buttonStyle(BoardKeyStyle(height: 56*u, size: 21*u)).frame(width: 184*u)
            }
            VStack(spacing: 4) {
                Text(verbatim: subtitle).boardText(54*u).foregroundStyle(.mint)
                Text(verbatim: value).boardText(285*u)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                Text(verbatim: detail).boardText(32*u).foregroundStyle(.white.opacity(0.8))
            }
            .padding(18*u).panel()
            if !finished {
                HStack(spacing: 14) {
                    Button { record(false) } label: {
                        Label(checkout ? "Nije uspelo" : "Miss", systemImage: "xmark.circle.fill")
                    }.buttonStyle(BoardKeyStyle(height: 116*u, tint: miss, size: 36*u))
                    Button { record(true) } label: {
                        Label(checkout ? "Checkout!" : "Pogodak", systemImage: "checkmark.circle.fill")
                    }.buttonStyle(BoardKeyStyle(height: 116*u, tint: go, size: 36*u))
                }
            }
        }
    }
}
