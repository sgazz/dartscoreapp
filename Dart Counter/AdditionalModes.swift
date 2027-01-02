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
            Text(text).font(.scoreBody).foregroundStyle(.secondary)
        } icon: {
            Image(systemName: icon).foregroundStyle(DartPalette.red)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

@MainActor
final class CricketStore: ObservableObject {
    let tracker: ModeTracker
    static let targets = [20, 19, 18, 17, 16, 15, 25]
    @Published var names: [String]
    @Published var scores: [Int]
    @Published var marks: [[Int: Int]]
    @Published var active = 0
    @Published var dartsInTurn = 0
    @Published var aim: Int?
    @Published var winner: Int?

    init(names: [String], profiles: [UUID?] = [], sink: ModeResults? = nil) {
        tracker = ModeTracker(.cricket, names: names, profiles: profiles, sink: sink)

        self.names = names
        scores = Array(repeating: 0, count: names.count)
        marks = Array(repeating: [:], count: names.count)
    }

    func hit(_ target: Int, multiplier: Int) {
        guard winner == nil, Self.targets.contains(target), (1...3).contains(multiplier) else { return }
        tracker.players[active].noteAim(aim, actual: target)
        aim = nil
        tracker.players[active].record(target: target, multiplier: multiplier)
        let old = marks[active][target, default: 0]
        let new = old + multiplier
        if old < 3 && new >= 3 {
            tracker.players[active].closedFields = (tracker.players[active].closedFields ?? 0) + 1
        }
        marks[active][target] = min(3, new)
        FeedbackManager.shared.play(.tap)
        let overflow = max(0, new - 3)
        let opponentsOpen = marks.indices.contains { $0 != active && marks[$0][target, default: 0] < 3 }
        tracker.players[active].marks += opponentsOpen ? multiplier : min(3 - old, multiplier)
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
        tracker.players[active].noteAim(aim, actual: nil)
        aim = nil
        tracker.players[active].record(target: nil, multiplier: 0)
        dartsInTurn += 1
        if dartsInTurn == 3 {
            active = (active + 1) % names.count
            dartsInTurn = 0
        }
    }

    private func checkWinner() {
        let closed = Self.targets.allSatisfy { marks[active][$0, default: 0] >= 3 }
        let leading = scores.indices.allSatisfy { $0 == active || scores[active] >= scores[$0] }
        if closed && leading {
            winner = active
            tracker.finish(winner: active, scores: scores)
            FeedbackManager.shared.play(.success)
        }
    }
}

#if os(macOS)
private struct MacModeSetup<Actions: View>: View {
    let title: String
    let description: LocalizedStringKey
    let minimum: Int
    @Binding var count: Int
    @Binding var names: [String]
    @Binding var profileIDs: [UUID?]
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                Text(verbatim: title).font(.system(size: 34, weight: .heavy, design: .rounded))
                HStack(alignment: .top, spacing: 22) {
                    VStack(alignment: .leading, spacing: 22) {
                        ModeDescription(description, icon: "info.circle.fill")
                        Divider()
                        Text("BROJ IGRAČA").font(.scoreHeading)
                        macSegments(Array(minimum...4), selection: $count) { String($0) }
                        actions()
                    }
                    .padding(24).frame(maxWidth: .infinity).sportsSurface()
                    VStack(alignment: .leading, spacing: 16) {
                        Text("IMENA").font(.scoreHeading)
                        ForEach(0..<count, id: \.self) { index in
                            ModeNameField(number: index + 1, name: $names[index], profileID: $profileIDs[index], used: Array(profileIDs.prefix(count)))
                                .padding(10).background(.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                        }
                        Text("Izaberi profil za ličnu statistiku. Ručni unos je gost.")
                            .font(.scoreBody).foregroundStyle(.secondary)
                    }
                    .padding(24).frame(maxWidth: .infinity).sportsSurface()
                }
            }.frame(maxWidth: 1200).padding(28).frame(maxWidth: .infinity)
        }
    }
}
#endif

// The match rules and roster stay together as the window changes shape.
private struct TabletModeSetup<Actions: View>: View {
    let title: String
    let description: LocalizedStringKey
    let minimum: Int
    @Binding var count: Int
    @Binding var names: [String]
    @Binding var profileIDs: [UUID?]
    @ViewBuilder let actions: () -> Actions
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        GeometryReader { proxy in
            let split = proxy.size.width > proxy.size.height && proxy.size.width >= 840 && type <= .xxLarge
            let panels = split ? AnyLayout(HStackLayout(alignment: .top, spacing: 20))
                               : AnyLayout(VStackLayout(spacing: 20))
            ScrollView {
                VStack(spacing: 24) {
                    panels {
                        VStack(alignment: .leading, spacing: 20) {
                            Label(title, systemImage: "scope")
                                .sportsScore(.largeTitle)
                                .accessibilityAddTraits(.isHeader)
                            Text(description).font(.title3)
                            Divider()
                            Text("BROJ IGRAČA").font(.scoreHeading)
                            ModeSegments(labels: (minimum...4).map(String.init), choice: $count, offset: minimum, height: 64)
                        }
                        .padding(24).frame(maxWidth: .infinity, alignment: .leading).sportsSurface()
                        VStack(alignment: .leading, spacing: 12) {
                            Text("IMENA").font(.scoreHeading)
                            ForEach(0..<count, id: \.self) { index in
                                ModeNameField(number: index + 1, name: $names[index],
                                              profileID: $profileIDs[index], used: Array(profileIDs.prefix(count)))
                                    .font(.title3).padding(10)
                                    .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
                            }
                            Text("Izaberi profil za ličnu statistiku. Ručni unos je gost.")
                                .font(.scoreBody).foregroundStyle(.secondary)
                        }
                        .padding(24).frame(maxWidth: .infinity).sportsSurface()
                    }
                    VStack(spacing: 12) { actions() }
                        .controlSize(.large).font(.scoreHeading).frame(maxWidth: 640)
                }
                .padding(20)
                .frame(maxWidth: split ? 1240 : 780, minHeight: proxy.size.height)
                .frame(maxWidth: .infinity)
            }
        }
    }
}

struct CricketSetupView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var playerCount = 2
    @State private var names = Array(repeating: "", count: 4)
    @State private var profileIDs = [UUID?](repeating: nil, count: 4)
    @State private var store: CricketStore?
    @State private var paused = false

    var body: some View {
        ScreenStack {
            Group {
                if let store, !paused { CricketGameView(store: store) { self.store = nil } }
                else {
                    #if os(macOS)
                    MacModeSetup(title: "Cricket", description: "Zatvori brojeve od 15 do 20 i Bull pre protivnika, uz više osvojenih poena.",
                                 minimum: 1, count: $playerCount, names: $names, profileIDs: $profileIDs) {
                        cricketActions
                    }.sportsScreen().navigationTitle("Cricket")
                    #else
                    if isTablet {
                        TabletModeSetup(title: "Cricket", description: "Zatvori brojeve od 15 do 20 i Bull pre protivnika, uz više osvojenih poena.",
                                     minimum: 1, count: $playerCount, names: $names, profileIDs: $profileIDs) {
                            cricketActions
                        }.sportsScreen().navigationTitle("Cricket")
                    } else {
                        MatchForm(first: "BROJ IGRAČA", second: "IMENA") {
                            Section {
                                ModeDescription("Zatvori brojeve od 15 do 20 i Bull pre protivnika, uz više osvojenih poena.", icon: "number.circle.fill")
                            }
                            Section("BROJ IGRAČA") {
                                Picker("Igrači", selection: $playerCount) {
                                    ForEach(1...4, id: \.self) { Text("\($0)").tag($0) }
                                }.matchPicker()
                            }
                        } trailing: {
                            Section {
                                ForEach(0..<playerCount, id: \.self) { index in
                                    ModeNameField(number: index + 1, name: $names[index], profileID: $profileIDs[index], used: Array(profileIDs.prefix(playerCount)))
                                }
                            } header: {
                                Text("IMENA")
                            } footer: {
                                Text("Izaberi profil za ličnu statistiku. Ručni unos je gost.")
                            }
                            cricketActions
                        }
                        .sportsScreen()
                        .navigationTitle("Cricket")
                    }
                    #endif
                }
            }
            .toolbar {
                ToolbarItem(placement: .screenBack) {
                    ScreenBack(confirm: paused) {
                        if usesFullScreens && store != nil && !paused { paused = true }
                        else { dismiss() }
                    }
                }
            }
        }
    }

    @ViewBuilder private var cricketActions: some View {
        if paused {
            Button("Nastavi partiju", systemImage: "play.fill") { paused = false }
        } else {
            Button("Započni Cricket", systemImage: "play.fill") {
                let cleaned = names.prefix(playerCount).enumerated().map { index, name in
                    let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
                    return value.isEmpty ? String(localized: "Igrač \(index + 1)") : value
                }
                store = CricketStore(names: cleaned, profiles: profileIDs)
            }
            .sportsButton(prominent: true)
            .frame(maxWidth: .infinity)
        }
    }
}

private struct CricketGameView: View {
    @ObservedObject var store: CricketStore
    let reset: () -> Void
    @State private var multiplier = 1

    var body: some View {
        Group {
            if usesFullScreens {
                CricketBoard(store: store, multiplier: $multiplier, reset: reset).sportsScreen()
            } else {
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
                                    HStack { Text(store.names[index]).font(.scoreHeading); Spacer(); Text("\(store.scores[index])").font(.title.bold()) }
                                    Text(index == store.active ? "NA POTEZU" : " ").font(.scoreDetail.bold()).foregroundStyle(DartPalette.red)
                                }
                                .padding().background(index == store.active ? DartPalette.red.opacity(0.14) : DartPalette.offWhite.opacity(0.05), in: RoundedRectangle(cornerRadius: 14))
                            }
                        }
                        Picker("Cilj sledeće strelice", selection: $store.aim) {
                            Text("Bez cilja").tag(Int?.none)
                            ForEach(CricketStore.targets, id: \.self) { number in
                                Text(number == 25 ? "Bull" : String(number)).tag(Optional(number))
                            }
                        }.pickerStyle(.menu)
                        Picker("Pogodak", selection: $multiplier) {
                            Text("Single").tag(1); Text("Double").tag(2); Text("Triple").tag(3)
                        }.matchPicker()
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
            }
        }
        .modeResult("Cricket", names: store.names, scores: store.scores,
                    winner: store.winner,
                    presented: Binding(get: { store.winner != nil }, set: { _ in }),
                    reset: reset)
        .onAppear { IdleTimerManager.shared.setGameActive(true) }
        .onDisappear { IdleTimerManager.shared.setGameActive(false) }
        .modeStats(ModeSnapshot(.cricket, store.tracker.players, scores: store.scores))
        .hubFrame(HubFrame(mode: "Cricket", names: store.names, scores: store.scores, active: store.active,
            winner: store.winner, darts: store.dartsInTurn,
            marks: store.marks.map { fields in CricketStore.targets.map { fields[$0] ?? 0 } }, performance: store.tracker.players.map { TVPerformance($0) }))
    }

    private func mark(_ count: Int) -> String { ["—", "/", "×", "⊗"][min(3, count)] }
}

struct TrainingHubView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var mode = 0
    @ObservedObject private var profiles = PlayerProfileStore.shared
    @State private var playerID: UUID?
    private var participant: ModePlayer {
        let profile = profiles.profiles.first { $0.id == playerID }
        return ModePlayer(name: profile?.name ?? String(localized: "Gost"), profileID: profile?.id)
    }

    private var practice: some View {
        Group {
            switch mode {
            case 0: AroundClockView(player: participant)
            case 1: Bobs27View(player: participant)
            default: CheckoutPracticeView(player: participant)
            }
        }.id(playerID)
    }

    var body: some View {
        ScreenStack {
            VStack {
                Picker("Igrač", selection: $playerID) {
                    Text("Gost").tag(UUID?.none)
                    ForEach(profiles.profiles) { player in Text(player.name).tag(Optional(player.id)) }
                }.pickerStyle(.menu).padding(.horizontal)
                if usesFullScreens {
                    ModeSegments(labels: ["Around", "Bob’s 27", "Checkout"], choice: $mode)
                        .padding(.horizontal)
                    practice
                } else {
                    Picker("Trening", selection: $mode) {
                        Text("Around").tag(0)
                        Text("Bob’s 27").tag(1)
                        Text("Checkout").tag(2)
                    }.matchPicker().padding()
                    ModeDescription("Vežbaj preciznost, double polja i checkout kombinacije kroz ciljane izazove.", icon: "figure.archery")
                        .padding(.horizontal)
                    ScrollView { practice }
                }
            }
            .sportsScreen()
            .navigationTitle("Trening")
            .toolbar { ToolbarItem(placement: usesFullScreens ? .screenBack : .automatic) { ScreenBack(fallback: "Gotovo") { dismiss() } } }
        }
        .onAppear { IdleTimerManager.shared.setGameActive(true) }
        .onDisappear { IdleTimerManager.shared.setGameActive(false) }
    }
}

private struct AroundClockView: View {
    let player: ModePlayer
    @State private var round: PracticeRound
    @State private var finished = false
    private var target: Int { round.number }
    private var darts: Int { round.player.darts }

    init(player: ModePlayer) {
        self.player = player
        _round = State(initialValue: PracticeRound(player: player))
    }

    var body: some View {
        Group {
            if usesFullScreens {
                PracticeBoard(title: "training.around.title", value: target == 21 ? "BULL" : String(target),
                              subtitle: String(localized: "POGODI"), detail: String(localized: "\(darts) bačenih strelica"),
                              record: record, reset: { round = PracticeRound(player: player); finished = false })
            } else {
                VStack(spacing: 24) {
                    Text("POGODI").font(.scoreNote.bold()).foregroundStyle(.secondary)
                    Text(target == 21 ? "BULL" : "\(target)").font(.system(size: 90, weight: .black, design: .rounded))
                    Text("\(darts) bačenih strelica").foregroundStyle(.secondary)
                    ViewThatFits {
                        HStack { aroundButtons }
                        VStack { aroundButtons }
                    }
                    .sportsButton(prominent: true).controlSize(.large)
                    Button("Reset") { round = PracticeRound(player: player); finished = false }.sportsButton()
                    Spacer()
                }.padding()
            }
        }
        .gameResult(Text("Krug završen sa \(darts) strelica!"), isPresented: $finished) {
            GameResultPanel(category: Text("Around the Clock"), status: "Trening završen", headline: Text(player.name),
                            metric: "Strelice", value: String(darts), primary: "Ponovo",
                            proceed: restartRound)
        } actions: {
            Button("Ponovo", action: restartRound)
        }
        .modeStats(ModeSnapshot(.around, [round.player], scores: [target]))
        .hubFrame(HubFrame(mode: "Around", names: [player.name], scores: [target], winner: finished ? 0 : nil,
            target: target, darts: darts, value: round.player.hits))
    }

    @ViewBuilder private var aroundButtons: some View {
        Button("Miss") { record(false) }
        Button("Pogodak") { record(true) }
    }

    private func restartRound() {
        round = PracticeRound(player: player)
        finished = false
    }

    private func record(_ hit: Bool) {
        if let result = round.around(hit) {
            ModeResults.shared.add(result)
            finished = true
        }
    }
}

private struct Bobs27View: View {
    let player: ModePlayer
    @State private var round: PracticeRound
    private var target: Int { round.number }
    private var score: Int { round.score }
    private var dart: Int { round.dart }

    init(player: ModePlayer) {
        self.player = player
        _round = State(initialValue: PracticeRound(player: player))
    }

    var body: some View {
        Group {
            if usesFullScreens {
                PracticeBoard(title: "BOB’S 27", value: String(score),
                              subtitle: target <= 20 ? String(localized: "Gađaj D\(target)") : String(localized: "Trening završen"),
                              detail: round.finished ? player.name : String(localized: "Strelica \(dart) od 3"),
                              finished: round.finished, record: { throwDart(hit: $0) }, reset: { round = PracticeRound(player: player) })
            } else {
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
                    Button("Reset") { round = PracticeRound(player: player) }.sportsButton()
                    Spacer()
                }.padding()
            }
        }
        .modeStats(ModeSnapshot(.bobs, [round.player], scores: [score]))
        .hubFrame(HubFrame(mode: "Bob’s 27", names: [player.name], scores: [score], winner: round.finished ? 0 : nil,
            target: target, darts: round.player.darts, value: round.player.hits))
    }
    @ViewBuilder private var bobsButtons: some View {
        Button("Miss") { throwDart(hit: false) }
        Button("Pogodak") { throwDart(hit: true) }
    }
    private func throwDart(hit: Bool) {
        if let result = round.bobs(hit) { ModeResults.shared.add(result) }
    }
}

private struct CheckoutPracticeView: View {
    let player: ModePlayer
    @State private var target = 40
    @State private var initialized = false
    @State private var best = 0
    @State private var targets: [Int: TargetCount] = [:]
    @State private var attempts = 0
    @State private var completed = 0
    var body: some View {
        Group {
            if usesFullScreens {
                PracticeBoard(title: "CHECKOUT", value: String(target),
                              subtitle: CheckoutTable.suggestion(for: target, doubleOut: true) ?? String(localized: "Nema izlaza"),
                              detail: String(localized: "\(completed) od \(attempts) završeno"),
                              checkout: true, record: { next(success: $0) }, reset: { target = randomCheckout() })
            } else {
                VStack(spacing: 20) {
                    Text("CHECKOUT").font(.scoreNote.bold()).foregroundStyle(.secondary)
                    Text("\(target)").font(.system(size: 90, weight: .black, design: .rounded))
                    Text(CheckoutTable.suggestion(for: target, doubleOut: true) ?? String(localized: "Nema izlaza")).font(.title3).foregroundStyle(DartPalette.green)
                    Text("\(completed) od \(attempts) završeno").foregroundStyle(.secondary)
                    ViewThatFits {
                        HStack { checkoutButtons }
                        VStack { checkoutButtons }
                    }.sportsButton(prominent: true).controlSize(.large)
                    Button("Novi zadatak") { target = randomCheckout() }.sportsButton()
                    Spacer()
                }.padding()
            }
        }.onAppear {
            if !initialized { target = randomCheckout(); initialized = true }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                StatisticsLink(mode: .checkout, rows: [LiveRow(name: player.name, profile: player.profileID,
                    metrics: [("Pokušaji", String(attempts)), ("Uspešni izlazi", String(completed)),
                              ("Uspešnost", ModeSummary.rate(completed, attempts)), ("Najbolji izlaz", best > 0 ? String(best) : "—")], fields: targets)])
            }
        }
        .hubFrame(HubFrame(mode: "Checkout", names: [player.name], scores: [target],
            target: target, total: attempts, value: completed))
    }
    @ViewBuilder private var checkoutButtons: some View {
        Button("Nije uspelo") { next(success: false) }
        Button("Checkout!") { next(success: true) }
    }
    private func next(success: Bool) {
        ModeResults.shared.add(PracticeRound.checkout(player: player, target: target, success: success))
        targets[target, default: TargetCount()].attempts += 1
        if success { targets[target, default: TargetCount()].hits += 1 }
        attempts += 1
        if success { completed += 1; best = max(best, target) }
        target = randomCheckout()
    }
    private func randomCheckout() -> Int {
        let options = (2...170).filter { CheckoutTable.suggestion(for: $0, doubleOut: true) != nil }
        return options.randomElement() ?? 40
    }
}

// MARK: - Party games

struct PartyGamesView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var playing = false
    @State private var paused = false
    private let mode: Int

    init(initialMode: Int = 0) {
        mode = min(2, max(0, initialMode))
    }

    var body: some View {
        ScreenStack {
            Group {
                switch mode {
                case 0: HighscoreModeView(playing: $playing, paused: $paused)
                case 1: ShanghaiModeView(playing: $playing, paused: $paused)
                default: KillerModeView(playing: $playing, paused: $paused)
                }
            }
            .sportsScreen()
            .navigationTitle(["Highscore", "Shanghai", "Killer"][mode])
            .toolbar {
                ToolbarItem(placement: .screenBack) {
                    ScreenBack(confirm: paused) {
                        if usesFullScreens && playing && !paused { paused = true }
                        else { dismiss() }
                    }
                }
            }
        }
        .onAppear { IdleTimerManager.shared.setGameActive(true) }
        .onDisappear { IdleTimerManager.shared.setGameActive(false) }
    }
}

private struct PartySetup: View {
    let title: String
    let description: LocalizedStringKey
    let start: ([String], [UUID?]) -> Void
    let resume: (() -> Void)?
    @State private var replace = false
    @State private var count = 2
    @State private var names = Array(repeating: "", count: 4)
    @State private var profileIDs = [UUID?](repeating: nil, count: 4)

    init(title: String, description: LocalizedStringKey, previous: [ModePlayer]?, resume: (() -> Void)?, start: @escaping ([String], [UUID?]) -> Void) {
        self.title = title
        self.description = description
        self.resume = resume
        self.start = start
        if let previous {
            _count = State(initialValue: previous.count)
            _profileIDs = State(initialValue: previous.map(\.profileID) + Array(repeating: nil, count: 4 - previous.count))
            _names = State(initialValue: previous.map(\.name) + Array(repeating: "", count: max(0, 4 - previous.count)))
        }
    }

    var body: some View {
        #if os(macOS)
        MacModeSetup(title: title, description: description, minimum: 2, count: $count, names: $names, profileIDs: $profileIDs) {
            if let resume {
                Button("Nastavi partiju", systemImage: "play.fill", action: resume).sportsButton(prominent: true)
            }
            startButton
        }
        #else
        if isTablet {
            TabletModeSetup(title: title, description: description, minimum: 2, count: $count, names: $names, profileIDs: $profileIDs) {
                if let resume {
                    Button("Nastavi partiju", systemImage: "play.fill", action: resume).sportsButton(prominent: true)
                }
                startButton
            }
        } else {
            MatchForm(first: "BROJ IGRAČA", second: "IMENA") {
                if let resume {
                    Button("Nastavi partiju", systemImage: "play.fill", action: resume)
                        .sportsButton(prominent: true)
                }
                Section {
                    ModeDescription(description, icon: "info.circle.fill")
                }
                Section("BROJ IGRAČA") {
                    Picker("Igrači", selection: $count) {
                        ForEach(2...4, id: \.self) { Text("\($0)").tag($0) }
                    }
                    .matchPicker()
                }
            } trailing: {
                Section {
                    ForEach(0..<count, id: \.self) { index in
                        ModeNameField(number: index + 1, name: $names[index], profileID: $profileIDs[index], used: Array(profileIDs.prefix(count)))
                    }
                } header: {
                    Text("IMENA")
                } footer: {
                    Text("Izaberi profil za ličnu statistiku. Ručni unos je gost.")
                }
                startButton
            }
        }
        #endif
    }

    private var startButton: some View {
        Button("Započni \(title)", systemImage: "play.fill") {
            if resume == nil { startMatch() } else { replace = true }
        }
        .confirmationDialog("Zameniti sačuvanu partiju?", isPresented: $replace, titleVisibility: .visible) {
            Button("Nova partija", role: .destructive, action: startMatch)
            Button("Otkaži", role: .cancel) {}
        }
        .sportsButton(prominent: true)
        .frame(maxWidth: .infinity)
    }

    private func startMatch() {
        start(names.prefix(count).enumerated().map { index, name in
            let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
            return clean.isEmpty ? String(localized: "Igrač \(index + 1)") : clean
        }, Array(profileIDs.prefix(count)))
    }
}

@MainActor
final class HighscoreStore: ObservableObject {
    let tracker: ModeTracker
    let names: [String]
    let rounds: Int
    @Published var scores: [Int]
    @Published var active = 0
    @Published var round = 1
    @Published var value = 60.0
    @Published var finished = false

    init(names: [String], rounds: Int = 10, profiles: [UUID?] = [], sink: ModeResults? = nil) {
        tracker = ModeTracker(.highscore, names: names, profiles: profiles, sink: sink)

        self.names = names; self.rounds = rounds
        scores = Array(repeating: 0, count: names.count)
    }

    func submit() {
        guard !finished else { return }
        tracker.players[active].rounds.append(Int(value))
        scores[active] += Int(value)
        FeedbackManager.shared.play(.tap)
        if active == names.count - 1 {
            if round == rounds {
                finished = true
                if let best = scores.indices.max(by: { scores[$0] < scores[$1] }) {
                    tracker.finish(winner: best, scores: scores)
                }
                FeedbackManager.shared.play(.success)
            }
            else { round += 1; active = 0 }
        } else { active += 1 }
        value = 60
    }
}

private struct HighscoreModeView: View {
    @Binding var playing: Bool
    @Binding var paused: Bool
    @State private var store: HighscoreStore?
    var body: some View {
        if let store, !paused {
            HighscoreGame(store: store) { self.store = nil; playing = false }
        } else {
            PartySetup(title: "Highscore", description: "Sakupi najveći ukupan rezultat tokom deset rundi.",
                       previous: store?.tracker.players, resume: paused ? { paused = false } : nil) { names, profiles in
                store = HighscoreStore(names: names, profiles: profiles)
                playing = true
                paused = false
            }
        }
    }
}

private struct HighscoreGame: View {
    @ObservedObject var store: HighscoreStore
    let reset: () -> Void
    var body: some View {
        Group {
            if usesFullScreens {
                HighscoreBoard(store: store, reset: reset)
            } else {
                ScrollView {
                    VStack(spacing: 18) {
                        Text("RUNDA \(store.round) / \(store.rounds)").font(.scoreNote.bold()).foregroundStyle(.secondary)
                        scoreCards(names: store.names, scores: store.scores, active: store.active)
                        Text("\(Int(store.value))").font(.system(size: 72, weight: .black, design: .rounded))
                        Slider(value: $store.value, in: 0...180, step: 1).tint(DartPalette.red)
                        Stepper("Rezultat runde: \(Int(store.value))", value: $store.value, in: 0...180, step: 1)
                        Button("Potvrdi rundu") { store.submit() }.sportsButton(prominent: true).controlSize(.large)
                        Button("Nova igra", action: reset).sportsButton()
                    }.padding()
                }
            }
        }
        .modeResult("Highscore", names: store.names, scores: store.scores,
                    winner: store.scores.indices.max { store.scores[$0] < store.scores[$1] },
                    presented: $store.finished,
                    reset: reset)
        .modeStats(ModeSnapshot(.highscore, store.tracker.players, scores: store.scores))
        .hubFrame(HubFrame(mode: "Highscore", names: store.names, scores: store.scores, active: store.active,
            winner: store.finished ? store.scores.indices.max(by: { store.scores[$0] < store.scores[$1] }) : nil,
            target: store.round, total: store.rounds, value: Int(store.value), performance: store.tracker.players.map { TVPerformance($0) }))
    }
}

@MainActor
final class ShanghaiStore: ObservableObject {
    let tracker: ModeTracker
    let names: [String]
    @Published var scores: [Int]
    @Published var active = 0
    @Published var target = 1
    @Published var darts = 0
    @Published var hits: Set<Int> = []
    @Published var winnerIndex: Int?
    init(names: [String], profiles: [UUID?] = [], sink: ModeResults? = nil) {
        tracker = ModeTracker(.shanghai, names: names, profiles: profiles, sink: sink)
        self.names = names
        scores = Array(repeating: 0, count: names.count)
    }
    func hit(_ multiplier: Int) {
        guard winnerIndex == nil else { return }
        tracker.players[active].record(target: target, multiplier: multiplier)
        defer {
            if let winnerIndex { tracker.finish(winner: winnerIndex, scores: scores) }
        }
        if multiplier > 0 { scores[active] += target * multiplier; hits.insert(multiplier) }
        darts += 1
        if darts == 3 {
            if hits == Set([1, 2, 3]) { tracker.players[active].shanghai = true; winnerIndex = active; FeedbackManager.shared.play(.success); return }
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
    @Binding var playing: Bool
    @Binding var paused: Bool
    @State private var store: ShanghaiStore?
    var body: some View {
        if let store, !paused {
            ShanghaiGame(store: store) { self.store = nil; playing = false }
        } else {
            PartySetup(title: "Shanghai", description: "Pogađaj redom brojeve 1–20; Single, Double i Triple u istoj rundi donose trenutnu pobedu.",
                       previous: store?.tracker.players, resume: paused ? { paused = false } : nil) { names, profiles in
                store = ShanghaiStore(names: names, profiles: profiles)
                playing = true
                paused = false
            }
        }
    }
}

private struct ShanghaiGame: View {
    @ObservedObject var store: ShanghaiStore
    let reset: () -> Void
    var body: some View {
        Group {
            if usesFullScreens {
                ShanghaiBoard(store: store, reset: reset)
            } else {
                ScrollView {
                    VStack(spacing: 18) {
                        Text("CILJ").font(.scoreNote.bold()).foregroundStyle(.secondary)
                        Text("\(store.target)").font(.system(size: 88, weight: .black, design: .rounded))
                        scoreCards(names: store.names, scores: store.scores, active: store.active)
                        Text("Strelica \(store.darts + 1) od 3").foregroundStyle(.secondary)
                        HStack {
                            Button("Miss") { store.hit(0) }
                            Button("Single") { store.hit(1) }
                            Button("Double") { store.hit(2) }
                            Button("Triple") { store.hit(3) }
                        }.sportsButton(prominent: true)
                        Text("Shanghai = Single + Double + Triple u istoj rundi").font(.scoreNote).foregroundStyle(.secondary)
                        Button("Nova igra", action: reset).sportsButton()
                    }.padding()
                }
            }
        }
        .modeResult("Shanghai", names: store.names, scores: store.scores,
                    winner: store.winnerIndex,
                    presented: Binding(get: { store.winnerIndex != nil }, set: { _ in }),
                    reset: reset)
        .modeStats(ModeSnapshot(.shanghai, store.tracker.players, scores: store.scores))
        .hubFrame(HubFrame(mode: "Shanghai", names: store.names, scores: store.scores, active: store.active,
            winner: store.winnerIndex, target: store.target, darts: store.darts, marks: [store.hits.sorted()], performance: store.tracker.players.map { TVPerformance($0) }))
    }
}

@MainActor
final class KillerStore: ObservableObject {
    let tracker: ModeTracker
    let names: [String]
    let numbers: [Int]
    @Published var lives: [Int]
    @Published var marks: [Int]
    @Published var active = 0
    @Published var darts = 0
    @Published var multiplier = 1
    @Published var winnerIndex: Int?
    init(names: [String], profiles: [UUID?] = [], sink: ModeResults? = nil) {
        tracker = ModeTracker(.killer, names: names, profiles: profiles, sink: sink)

        self.names = names; numbers = Array(1...names.count)
        lives = Array(repeating: 3, count: names.count); marks = Array(repeating: 0, count: names.count)
    }
    func hit(player target: Int?) {
        guard winnerIndex == nil else { return }
        let wasKiller = marks[active] == 3
        if wasKiller {
            tracker.players[active].attacks = (tracker.players[active].attacks ?? 0) + 1
            let hit = target.map { $0 != active && lives[$0] > 0 } ?? false
            tracker.players[active].attackHits = (tracker.players[active].attackHits ?? 0) + (hit ? 1 : 0)
        }
        tracker.players[active].record(target: target.map { numbers[$0] }, multiplier: target == nil ? 0 : multiplier)
        if let target, lives[target] > 0 {
            if marks[active] < 3, target == active { marks[active] = min(3, marks[active] + multiplier) }
            else if wasKiller, target != active {
                lives[target] = max(0, lives[target] - multiplier)
                tracker.players[target].livesLost = 3 - lives[target]
                if lives[target] == 0 { tracker.players[active].eliminations += 1 }
            }
            if !wasKiller && marks[active] == 3 {
                tracker.players[active].killerAt = tracker.players[active].darts
            }
        }
        darts += 1
        let alive = lives.indices.filter { lives[$0] > 0 }
        if alive.count == 1 { tracker.finish(winner: alive[0], scores: lives); winnerIndex = alive[0]; FeedbackManager.shared.play(.success); return }
        if darts == 3 {
            darts = 0
            repeat { active = (active + 1) % names.count } while lives[active] == 0
        }
    }
}

private struct KillerModeView: View {
    @Binding var playing: Bool
    @Binding var paused: Bool
    @State private var store: KillerStore?
    var body: some View {
        if let store, !paused {
            KillerGame(store: store) { self.store = nil; playing = false }
        } else {
            PartySetup(title: "Killer", description: "Postani Killer pogađanjem svog broja, a zatim oduzimaj živote protivnicima.",
                       previous: store?.tracker.players, resume: paused ? { paused = false } : nil) { names, profiles in
                store = KillerStore(names: names, profiles: profiles)
                playing = true
                paused = false
            }
        }
    }
}

private struct KillerGame: View {
    @ObservedObject var store: KillerStore
    let reset: () -> Void
    var body: some View {
        Group {
            if usesFullScreens {
                KillerBoard(store: store, reset: reset)
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        Picker("Množilac", selection: $store.multiplier) {
                            Text("Single").tag(1); Text("Double").tag(2); Text("Triple").tag(3)
                        }.matchPicker()
                        ForEach(store.names.indices, id: \.self) { index in
                            Button { store.hit(player: index) } label: {
                                HStack {
                                    Text("\(store.numbers[index])").font(.title.bold()).frame(width: 42)
                                    VStack(alignment: .leading) {
                                        Text(store.names[index]).font(.scoreHeading)
                                        Text(store.marks[index] == 3 ? "KILLER" : "Oznake: \(store.marks[index])/3").font(.scoreNote).foregroundStyle(store.marks[index] == 3 ? DartPalette.red : .secondary)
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
            }
        }
        .modeResult("Killer", names: store.names, scores: store.lives,
                    winner: store.winnerIndex,
                    presented: Binding(get: { store.winnerIndex != nil }, set: { _ in }),
                    metric: "Životi", reset: reset)
        .modeStats(ModeSnapshot(.killer, store.tracker.players, scores: store.lives))
        .hubFrame(HubFrame(mode: "Killer", names: store.names, scores: store.lives, active: store.active,
            winner: store.winnerIndex, darts: store.darts, marks: zip(store.numbers, store.marks).map { [$0.0, $0.1] }, performance: store.tracker.players.map { TVPerformance($0) }))
    }
}

@ViewBuilder
private func scoreCards(names: [String], scores: [Int], active: Int) -> some View {
    ForEach(names.indices, id: \.self) { index in
        HStack { Text(names[index]).fontWeight(index == active ? .bold : .regular); Spacer(); Text("\(scores[index])").font(.title2.bold()).monospacedDigit() }
            .padding().background(index == active ? DartPalette.red.opacity(0.13) : .gray.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }
}
