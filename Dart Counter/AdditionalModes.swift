import SwiftUI
import Combine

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
    @State private var names = ["Igrač 1", "Igrač 2", "Igrač 3", "Igrač 4"]
    @State private var store: CricketStore?

    var body: some View {
        NavigationStack {
            Group {
                if let store { CricketGameView(store: store) { self.store = nil } }
                else {
                    Form {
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
                                return value.isEmpty ? "Igrač \(index + 1)" : value
                            }
                            store = CricketStore(names: cleaned)
                        }
                        .buttonStyle(.borderedProminent)
                        .frame(maxWidth: .infinity)
                    }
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
                Button("Miss") { store.miss() }.buttonStyle(.bordered)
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
                switch mode {
                case 0: AroundClockView()
                case 1: Bobs27View()
                default: CheckoutPracticeView()
                }
            }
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
            .buttonStyle(.borderedProminent).controlSize(.large)
            Button("Reset") { target = 1; darts = 0; finished = false }.buttonStyle(.bordered)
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
                .buttonStyle(.borderedProminent).controlSize(.large)
            }
            Button("Reset") { target = 1; score = 27; hits = 0; dart = 1 }.buttonStyle(.bordered)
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
            Text(CheckoutTable.suggestion(for: target, doubleOut: true) ?? "Nema izlaza").font(.title3).foregroundStyle(DartPalette.cream)
            Text("\(completed) od \(attempts) završeno").foregroundStyle(.secondary)
            ViewThatFits {
                HStack { checkoutButtons }
                VStack { checkoutButtons }
            }.buttonStyle(.borderedProminent).controlSize(.large)
            Button("Novi zadatak") { target = randomCheckout() }.buttonStyle(.bordered)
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
