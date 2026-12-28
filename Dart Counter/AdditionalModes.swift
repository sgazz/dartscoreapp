import SwiftUI
import Combine

struct ModeDescription: View {
    let text: LocalizedStringKey
    let icon: String

    init(_ text: LocalizedStringKey, icon: String) {
        self.text = text
        self.icon = icon
    }

    var body: some View {
        Label {
            Text(text).font(.subheadline).foregroundStyle(.secondary)
        } icon: {
            Image(systemName: icon).foregroundStyle(DartPalette.red)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@MainActor
final class CricketStore: ObservableObject {
    static let targets = [20, 19, 18, 17, 16, 15, 25]
    @Published var names: [String]
    @Published var scores: [Int]
    @Published var marks: [[Int: Int]]
    @Published var active = 0
    @Published var dartsInTurn = 0
    @Published var winner: Int?

    init(names: [String]) {
        self.names = names
        scores = Array(repeating: 0, count: names.count)
        marks = Array(repeating: [:], count: names.count)
    }

    func hit(_ target: Int, multiplier: Int) {
        guard winner == nil, Self.targets.contains(target), (1...3).contains(multiplier) else { return }
        let old = marks[active][target, default: 0]
        let new = old + multiplier
        marks[active][target] = min(3, new)
        FeedbackManager.shared.play(.tap)
        let overflow = max(0, new - 3)
        let opponentsOpen = marks.indices.contains { $0 != active && marks[$0][target, default: 0] < 3 }
        if overflow > 0 && opponentsOpen { scores[active] += overflow * target }
        dartsInTurn += 1
        checkWinner()
        if dartsInTurn == 3 && winner == nil {
            active = (active + 1) % names.count
            dartsInTurn = 0
        }
    }

    func miss() {
        guard winner == nil else { return }
        dartsInTurn += 1
        if dartsInTurn == 3 {
            active = (active + 1) % names.count
            dartsInTurn = 0
        }
    }

    private func checkWinner() {
        let closed = Self.targets.allSatisfy { marks[active][$0, default: 0] >= 3 }
        let leading = scores.indices.allSatisfy { $0 == active || scores[active] >= scores[$0] }
        if closed && leading { winner = active; FeedbackManager.shared.play(.success) }
    }
}

struct CricketSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var playerCount = 2
    @State private var names = Array(repeating: "", count: 4)
    @State private var store: CricketStore?

    var body: some View {
        NavigationStack {
            Group {
                if let store { CricketGameView(store: store) { self.store = nil } }
                else {
                    Form {
                        Section {
                            ModeDescription("Zatvori brojeve od 15 do 20 i Bull pre protivnika, uz više osvojenih poena.", icon: "number.circle.fill")
                        }
                        Section("BROJ IGRAČA") {
                            Picker("Igrači", selection: $playerCount) {
                                ForEach(1...4, id: \.self) { Text("\($0)").tag($0) }
                            }.pickerStyle(.segmented)
                        }
                        Section("IMENA") {
                            ForEach(0..<playerCount, id: \.self) { index in
                                TextField("Igrač \(index + 1)", text: $names[index])
                            }
                        }
                        Button("Započni Cricket", systemImage: "play.fill") {
                            let cleaned = names.prefix(playerCount).enumerated().map { index, name in
                                let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
                                return value.isEmpty ? String(localized: "Igrač \(index + 1)") : value
                            }
                            store = CricketStore(names: cleaned)
                        }
                        .sportsButton(prominent: true)
                        .frame(maxWidth: .infinity)
                    }
                    .sportsScreen()
                    .navigationTitle("Cricket")
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Gotovo") { dismiss() } } }
        }
    }
}

private struct CricketGameView: View {
    @ObservedObject var store: CricketStore
    let reset: () -> Void
    @State private var multiplier = 1

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    Text("CRICKET").font(.largeTitle.bold())
                    Spacer()
                    Button("Nova", action: reset)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170))], spacing: 10) {
                    ForEach(store.names.indices, id: \.self) { index in
                        VStack(alignment: .leading) {
                            HStack { Text(store.names[index]).font(.headline); Spacer(); Text("\(store.scores[index])").font(.title.bold()) }
                            Text(index == store.active ? "NA POTEZU" : " ").font(.caption2.bold()).foregroundStyle(DartPalette.red)
                        }
                        .padding().background(index == store.active ? DartPalette.red.opacity(0.14) : DartPalette.offWhite.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
                    }
                }
                Picker("Pogodak", selection: $multiplier) {
                    Text("Single").tag(1); Text("Double").tag(2); Text("Triple").tag(3)
                }.pickerStyle(.segmented)
                ForEach(CricketStore.targets, id: \.self) { target in
                    HStack {
                        Text(target == 25 ? "BULL" : "\(target)").font(.title2.bold()).frame(width: 65)
                        ForEach(store.names.indices, id: \.self) { player in
                            Text(mark(store.marks[player][target, default: 0]))
                                .font(.title2.bold()).frame(maxWidth: .infinity)
                        }
                        Button { store.hit(target, multiplier: target == 25 ? min(2, multiplier) : multiplier) } label: {
                            Image(systemName: "plus.circle.fill").font(.title2)
                        }
                    }.padding(.horizontal)
                }
                Button("Miss") { store.miss() }.sportsButton()
                Text("Strelica \(store.dartsInTurn + 1) od 3").foregroundStyle(.secondary)
            }.padding(24)
        }
        .alert("Pobednik: \(store.winner.map { store.names[$0] } ?? "")", isPresented: Binding(get: { store.winner != nil }, set: { _ in })) {
            Button("Nova igra", action: reset)
        }
        .onAppear { IdleTimerManager.shared.setGameActive(true) }
        .onDisappear { IdleTimerManager.shared.setGameActive(false) }
    }

    private func mark(_ count: Int) -> String { ["—", "/", "×", "⊗"][min(3, count)] }
}

struct TrainingHubView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var mode = 0

    var body: some View {
        NavigationStack {
            VStack {
                Picker("Trening", selection: $mode) {
                    Text("Around").tag(0)
                    Text("Bob’s 27").tag(1)
                    Text("Checkout").tag(2)
                }.pickerStyle(.segmented).padding()
                ModeDescription("Vežbaj preciznost, double polja i checkout kombinacije kroz ciljane izazove.", icon: "figure.archery")
                    .padding(.horizontal)
                switch mode {
                case 0: AroundClockView()
                case 1: Bobs27View()
                default: CheckoutPracticeView()
                }
            }
            .sportsScreen()
            .navigationTitle("Trening")
            .toolbar { Button("Gotovo") { dismiss() } }
        }
        .onAppear { IdleTimerManager.shared.setGameActive(true) }
        .onDisappear { IdleTimerManager.shared.setGameActive(false) }
    }
}

private struct AroundClockView: View {
    @State private var target = 1
    @State private var darts = 0
    @State private var finished = false
    var body: some View {
        VStack(spacing: 24) {
            Text("POGODI").font(.caption.bold()).foregroundStyle(.secondary)
            Text(target == 21 ? "BULL" : "\(target)").font(.system(size: 90, weight: .black, design: .rounded))
            Text("\(darts) bačenih strelica").foregroundStyle(.secondary)
            ViewThatFits {
                HStack { aroundButtons }
                VStack { aroundButtons }
            }
            .sportsButton(prominent: true).controlSize(.large)
            Button("Reset") { target = 1; darts = 0; finished = false }.sportsButton()
            Spacer()
        }.padding().alert("Krug završen sa \(darts) strelica!", isPresented: $finished) { Button("Ponovo") { target = 1; darts = 0 } }
    }

    @ViewBuilder private var aroundButtons: some View {
        Button("Miss") { darts += 1 }
        Button("Pogodak") { darts += 1; if target == 21 { finished = true } else { target += 1 } }
    }
}

private struct Bobs27View: View {
    @State private var target = 1
    @State private var score = 27
    @State private var hits = 0
    @State private var dart = 1
    var body: some View {
        VStack(spacing: 18) {
            Text("BOB’S 27").font(.title.bold())
            Text("\(score)").font(.system(size: 72, weight: .black, design: .rounded)).foregroundStyle(score < 0 ? DartPalette.red : .primary)
            Text(target <= 20 ? "Gađaj D\(target)" : "Trening završen").font(.title2)
            if target <= 20 {
                Text("Strelica \(dart) od 3").foregroundStyle(.secondary)
                ViewThatFits {
                    HStack { bobsButtons }
                    VStack { bobsButtons }
                }
                .sportsButton(prominent: true).controlSize(.large)
            }
            Button("Reset") { target = 1; score = 27; hits = 0; dart = 1 }.sportsButton()
            Spacer()
        }.padding()
    }
    @ViewBuilder private var bobsButtons: some View {
        Button("Miss") { throwDart(hit: false) }
        Button("Pogodak") { throwDart(hit: true) }
    }
    private func throwDart(hit: Bool) {
        if hit { hits += 1 }
        if dart == 3 {
            score += hits > 0 ? hits * target * 2 : -(target * 2)
            target += 1; dart = 1; hits = 0
        } else { dart += 1 }
    }
}

private struct CheckoutPracticeView: View {
    @State private var target = 40
    @State private var attempts = 0
    @State private var completed = 0
    var body: some View {
        VStack(spacing: 20) {
            Text("CHECKOUT").font(.caption.bold()).foregroundStyle(.secondary)
            Text("\(target)").font(.system(size: 90, weight: .black, design: .rounded))
            Text(CheckoutTable.suggestion(for: target, doubleOut: true) ?? String(localized: "Nema izlaza")).font(.title3).foregroundStyle(DartPalette.green)
            Text("\(completed) od \(attempts) završeno").foregroundStyle(.secondary)
            ViewThatFits {
                HStack { checkoutButtons }
                VStack { checkoutButtons }
            }.sportsButton(prominent: true).controlSize(.large)
            Button("Novi zadatak") { target = randomCheckout() }.sportsButton()
            Spacer()
        }.padding().onAppear { target = randomCheckout() }
    }
    @ViewBuilder private var checkoutButtons: some View {
        Button("Nije uspelo") { next(success: false) }
        Button("Checkout!") { next(success: true) }
    }
    private func next(success: Bool) { attempts += 1; if success { completed += 1 }; target = randomCheckout() }
    private func randomCheckout() -> Int {
        let options = (2...170).filter { CheckoutTable.suggestion(for: $0, doubleOut: true) != nil }
        return options.randomElement() ?? 40
    }
}

// MARK: - Party games

struct PartyGamesView: View {
    @Environment(\.dismiss) private var dismiss
    private let mode: Int

    init(initialMode: Int = 0) {
        mode = min(2, max(0, initialMode))
    }

    var body: some View {
        NavigationStack {
            Group {
                switch mode {
                case 0: HighscoreModeView()
                case 1: ShanghaiModeView()
                default: KillerModeView()
                }
            }
            .sportsScreen()
            .navigationTitle(["Highscore", "Shanghai", "Killer"][mode])
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Gotovo") { dismiss() } } }
        }
        .onAppear { IdleTimerManager.shared.setGameActive(true) }
        .onDisappear { IdleTimerManager.shared.setGameActive(false) }
    }
}

private struct PartySetup: View {
    let title: String
    let description: LocalizedStringKey
    let start: ([String]) -> Void
    @State private var count = 2
    @State private var names = Array(repeating: "", count: 4)

    var body: some View {
        Form {
            Section {
                ModeDescription(description, icon: "info.circle.fill")
            }
            Section("BROJ IGRAČA") {
                Picker("Igrači", selection: $count) {
                    ForEach(2...4, id: \.self) { Text("\($0)").tag($0) }
                }
                .pickerStyle(.segmented)
            }
            Section("IMENA") {
                ForEach(0..<count, id: \.self) { index in
                    TextField("Igrač \(index + 1)", text: $names[index])
                }
            }
            Button("Započni \(title)", systemImage: "play.fill") {
                start(names.prefix(count).enumerated().map { index, name in
                    let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    return clean.isEmpty ? String(localized: "Igrač \(index + 1)") : clean
                })
            }
            .sportsButton(prominent: true)
            .frame(maxWidth: .infinity)
        }
    }
}

@MainActor
private final class HighscoreStore: ObservableObject {
    let names: [String]
    let rounds: Int
    @Published var scores: [Int]
    @Published var active = 0
    @Published var round = 1
    @Published var value = 60.0
    @Published var finished = false

    init(names: [String], rounds: Int = 10) {
        self.names = names; self.rounds = rounds
        scores = Array(repeating: 0, count: names.count)
    }

    func submit() {
        guard !finished else { return }
        scores[active] += Int(value)
        FeedbackManager.shared.play(.tap)
        if active == names.count - 1 {
            if round == rounds { finished = true; FeedbackManager.shared.play(.success) }
            else { round += 1; active = 0 }
        } else { active += 1 }
        value = 60
    }
}

private struct HighscoreModeView: View {
    @State private var store: HighscoreStore?
    var body: some View {
        if let store { HighscoreGame(store: store) { self.store = nil } }
        else { PartySetup(title: "Highscore", description: "Sakupi najveći ukupan rezultat tokom deset rundi.") { store = HighscoreStore(names: $0) } }
    }
}

private struct HighscoreGame: View {
    @ObservedObject var store: HighscoreStore
    let reset: () -> Void
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Text("RUNDA \(store.round) / \(store.rounds)").font(.caption.bold()).foregroundStyle(.secondary)
                scoreCards(names: store.names, scores: store.scores, active: store.active)
                Text("\(Int(store.value))").font(.system(size: 72, weight: .black, design: .rounded))
                Slider(value: $store.value, in: 0...180, step: 1).tint(DartPalette.red)
                Stepper("Rezultat runde: \(Int(store.value))", value: $store.value, in: 0...180, step: 1)
                Button("Potvrdi rundu") { store.submit() }.sportsButton(prominent: true).controlSize(.large)
                Button("Nova igra", action: reset).sportsButton()
            }.padding()
        }
        .alert("Pobednik: \(winner(store.names, store.scores))", isPresented: $store.finished) { Button("Nova igra", action: reset) }
    }
}

@MainActor
private final class ShanghaiStore: ObservableObject {
    let names: [String]
    @Published var scores: [Int]
    @Published var active = 0
    @Published var target = 1
    @Published var darts = 0
    @Published var hits: Set<Int> = []
    @Published var winnerIndex: Int?
    init(names: [String]) { self.names = names; scores = Array(repeating: 0, count: names.count) }
    func hit(_ multiplier: Int) {
        guard winnerIndex == nil else { return }
        if multiplier > 0 { scores[active] += target * multiplier; hits.insert(multiplier) }
        darts += 1
        if darts == 3 {
            if hits == Set([1, 2, 3]) { winnerIndex = active; FeedbackManager.shared.play(.success); return }
            hits = []; darts = 0
            if active == names.count - 1 {
                active = 0
                if target == 20 { winnerIndex = scores.indices.max(by: { scores[$0] < scores[$1] }); FeedbackManager.shared.play(.success) }
                else { target += 1 }
            } else { active += 1 }
        }
    }
}

private struct ShanghaiModeView: View {
    @State private var store: ShanghaiStore?
    var body: some View {
        if let store { ShanghaiGame(store: store) { self.store = nil } }
        else { PartySetup(title: "Shanghai", description: "Pogađaj redom brojeve 1–20; Single, Double i Triple u istoj rundi donose trenutnu pobedu.") { store = ShanghaiStore(names: $0) } }
    }
}

private struct ShanghaiGame: View {
    @ObservedObject var store: ShanghaiStore
    let reset: () -> Void
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Text("CILJ").font(.caption.bold()).foregroundStyle(.secondary)
                Text("\(store.target)").font(.system(size: 88, weight: .black, design: .rounded))
                scoreCards(names: store.names, scores: store.scores, active: store.active)
                Text("Strelica \(store.darts + 1) od 3").foregroundStyle(.secondary)
                HStack {
                    Button("Miss") { store.hit(0) }
                    Button("Single") { store.hit(1) }
                    Button("Double") { store.hit(2) }
                    Button("Triple") { store.hit(3) }
                }.sportsButton(prominent: true)
                Text("Shanghai = Single + Double + Triple u istoj rundi").font(.caption).foregroundStyle(.secondary)
                Button("Nova igra", action: reset).sportsButton()
            }.padding()
        }
        .alert("Pobednik: \(store.winnerIndex.map { store.names[$0] } ?? "")", isPresented: Binding(get: { store.winnerIndex != nil }, set: { _ in })) { Button("Nova igra", action: reset) }
    }
}

@MainActor
private final class KillerStore: ObservableObject {
    let names: [String]
    let numbers: [Int]
    @Published var lives: [Int]
    @Published var marks: [Int]
    @Published var active = 0
    @Published var darts = 0
    @Published var multiplier = 1
    @Published var winnerIndex: Int?
    init(names: [String]) {
        self.names = names; numbers = Array(1...names.count)
        lives = Array(repeating: 3, count: names.count); marks = Array(repeating: 0, count: names.count)
    }
    func hit(player target: Int?) {
        guard winnerIndex == nil else { return }
        if let target, lives[target] > 0 {
            if marks[active] < 3, target == active { marks[active] = min(3, marks[active] + multiplier) }
            else if marks[active] == 3, target != active { lives[target] = max(0, lives[target] - multiplier) }
        }
        darts += 1
        let alive = lives.indices.filter { lives[$0] > 0 }
        if alive.count == 1 { winnerIndex = alive[0]; FeedbackManager.shared.play(.success); return }
        if darts == 3 {
            darts = 0
            repeat { active = (active + 1) % names.count } while lives[active] == 0
        }
    }
}

private struct KillerModeView: View {
    @State private var store: KillerStore?
    var body: some View {
        if let store { KillerGame(store: store) { self.store = nil } }
        else { PartySetup(title: "Killer", description: "Postani Killer pogađanjem svog broja, a zatim oduzimaj živote protivnicima.") { store = KillerStore(names: $0) } }
    }
}

private struct KillerGame: View {
    @ObservedObject var store: KillerStore
    let reset: () -> Void
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                Picker("Množilac", selection: $store.multiplier) {
                    Text("Single").tag(1); Text("Double").tag(2); Text("Triple").tag(3)
                }.pickerStyle(.segmented)
                ForEach(store.names.indices, id: \.self) { index in
                    Button { store.hit(player: index) } label: {
                        HStack {
                            Text("\(store.numbers[index])").font(.title.bold()).frame(width: 42)
                            VStack(alignment: .leading) {
                                Text(store.names[index]).font(.headline)
                                Text(store.marks[index] == 3 ? "KILLER" : "Oznake: \(store.marks[index])/3").font(.caption).foregroundStyle(store.marks[index] == 3 ? DartPalette.red : .secondary)
                            }
                            Spacer(); Text(String(repeating: "♥", count: store.lives[index])).foregroundStyle(DartPalette.red)
                        }.padding().background(index == store.active ? DartPalette.red.opacity(0.13) : .gray.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                    }.buttonStyle(.plain).disabled(store.lives[index] == 0)
                }
                Button("Miss") { store.hit(player: nil) }.sportsButton()
                Text("Strelica \(store.darts + 1) od 3").foregroundStyle(.secondary)
                Button("Nova igra", action: reset).sportsButton()
            }.padding()
        }
        .alert("Pobednik: \(store.winnerIndex.map { store.names[$0] } ?? "")", isPresented: Binding(get: { store.winnerIndex != nil }, set: { _ in })) { Button("Nova igra", action: reset) }
    }
}

@ViewBuilder
private func scoreCards(names: [String], scores: [Int], active: Int) -> some View {
    ForEach(names.indices, id: \.self) { index in
        HStack { Text(names[index]).fontWeight(index == active ? .bold : .regular); Spacer(); Text("\(scores[index])").font(.title2.bold()).monospacedDigit() }
            .padding().background(index == active ? DartPalette.red.opacity(0.13) : .gray.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }
}

private func winner(_ names: [String], _ scores: [Int]) -> String {
    guard let index = scores.indices.max(by: { scores[$0] < scores[$1] }) else { return "—" }
    return names[index]
}
