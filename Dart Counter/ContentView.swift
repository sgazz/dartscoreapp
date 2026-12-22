import SwiftUI

struct ContentView: View {
    @State private var game: GameStore? = ActiveGameStore.load().flatMap(GameStore.init(saved:))
    @State private var showUsabilitySettings = false
    @ObservedObject private var usability = UsabilitySettingsStore.shared

    var body: some View {
        NavigationStack {
            Group {
                if let game {
                    GameView(store: game) {
                        if game.isMatchOver, let winnerIndex = game.winnerIndex {
                            CupTournamentStore.shared.completeActiveMatch(winnerName: game.players[winnerIndex].name)
                        }
                        ActiveGameStore.clear()
                        self.game = nil
                    }
                } else {
                    SetupView { type, names, doubleOut, legsToWin, setsToWin, startingPlayerIndex, botDifficulty in
                        game = GameStore(
                            gameType: type,
                            playerNames: names,
                            doubleOut: doubleOut,
                            legsToWin: legsToWin,
                            setsToWin: setsToWin,
                            startingPlayerIndex: startingPlayerIndex,
                            botDifficulty: botDifficulty
                        )
                    }
                }
            }
        }
        .preferredColorScheme(usability.preferences.theme.colorScheme)
        .tint(DartPalette.red)
        .toolbar {
            ToolbarItem(placement: .secondaryAction) {
                Button("Podešavanja", systemImage: "gearshape") { showUsabilitySettings = true }
            }
        }
        .sheet(isPresented: $showUsabilitySettings) { UsabilitySettingsView().appSheetSizing() }
        .onReceive(NotificationCenter.default.publisher(for: .dartICloudDataDidChange)) { notification in
            let key = notification.userInfo?["key"] as? String
            if key == "dart-counter.active-game.v1", let saved = ActiveGameStore.load() {
                game = GameStore(saved: saved)
            } else if key == WatchBridge.key {
                WatchBridge.applyPendingVisit(to: game)
            }
        }
        .onAppear { WatchBridge.applyPendingVisit(to: game) }
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: .dartWatchVisitReceived)) { notification in
            guard let data = notification.object as? Data else { return }
            WatchBridge.applyReceivedData(data, to: game)
        }
        #endif
    }
}

private struct SetupView: View {
    @State private var gameType: GameType = .fiveOhOne
    @State private var playerCount = 2
    @State private var playerNames = ["Igrač 1", "Igrač 2", "Igrač 3", "Igrač 4"]
    @State private var startingPlayerIndex = 0
    @State private var doubleOut = true
    @State private var legsToWin = 2
    @State private var setsToWin = 1
    @State private var playAgainstBot = false
    @State private var botDifficulty: BotDifficulty = .beginner
    @State private var showHistory = false
    @State private var showProfiles = false
    @State private var showCricket = false
    @State private var showTraining = false
    @State private var showPartyGames = false
    @State private var partyGameMode = 0
    @State private var showCup = false
    @ObservedObject private var profiles = PlayerProfileStore.shared

    let start: (GameType, [String], Bool, Int, Int, Int, BotDifficulty?) -> Void

    init(start: @escaping (GameType, [String], Bool, Int, Int, Int, BotDifficulty?) -> Void) {
        self.start = start
        guard let saved = SetupPreferencesStore.load() else { return }
        let safeCount = min(4, max(1, saved.playerCount))
        var names = saved.playerNames
        while names.count < 4 { names.append("Igrač \(names.count + 1)") }
        _gameType = State(initialValue: saved.gameType)
        _playerCount = State(initialValue: safeCount)
        _playerNames = State(initialValue: Array(names.prefix(4)))
        _startingPlayerIndex = State(initialValue: min(saved.startingPlayerIndex, safeCount - 1))
        _doubleOut = State(initialValue: saved.doubleOut)
        _legsToWin = State(initialValue: min(3, max(1, saved.legsToWin)))
        _setsToWin = State(initialValue: min(3, max(1, saved.setsToWin ?? 1)))
    }

    var body: some View {
        ZStack {
            AppBackground()
            ScrollView {
                VStack(spacing: 28) {
                    VStack(spacing: 8) {
                        Image(systemName: "scope")
                            .font(.system(size: 46, weight: .bold))
                            .foregroundStyle(DartPalette.red)
                        Text("DART COUNTER")
                            .font(.system(.largeTitle, design: .rounded, weight: .black))
                        Text("Nova partija")
                            .foregroundStyle(.secondary)
                    }

                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                        Button { showCup = true } label: {
                            homeModeLabel("Kup", systemImage: "trophy.fill")
                        }
                        Button { showCricket = true } label: {
                            homeModeLabel("Cricket", systemImage: "number.circle.fill")
                        }
                        Button { showTraining = true } label: {
                            homeModeLabel("Trening", systemImage: "figure.archery")
                        }
                        Button { partyGameMode = 0; showPartyGames = true } label: {
                            homeModeLabel("Highscore", systemImage: "chart.bar.fill")
                        }
                        Button { partyGameMode = 1; showPartyGames = true } label: {
                            homeModeLabel("Shanghai", systemImage: "star.circle.fill")
                        }
                        Button { partyGameMode = 2; showPartyGames = true } label: {
                            homeModeLabel("Killer", systemImage: "bolt.circle.fill")
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .frame(maxWidth: 520)

                    VStack(spacing: 22) {
                        VStack(alignment: .leading, spacing: 10) {
                            SectionTitle("IGRA")
                            Picker("Igra", selection: $gameType) {
                                ForEach(GameType.allCases) { Text($0.title).tag($0) }
                            }
                            .pickerStyle(.segmented)
                        }

                        VStack(alignment: .leading, spacing: 10) {
                            SectionTitle("IGRAČI")
                            Toggle("Virtuelni protivnik", isOn: $playAgainstBot)
                                .tint(DartPalette.red)
                                .onChange(of: playAgainstBot) { _, enabled in
                                    if enabled { playerCount = 2; startingPlayerIndex = min(startingPlayerIndex, 1) }
                                }

                            if playAgainstBot {
                                Picker("Nivo bota", selection: $botDifficulty) {
                                    ForEach(BotDifficulty.allCases) { Text($0.title).tag($0) }
                                }
                                .pickerStyle(.segmented)
                            }

                            Picker("Broj igrača", selection: $playerCount) {
                                ForEach(1...4, id: \.self) { count in
                                    Text("\(count)").tag(count)
                                }
                            }
                            .pickerStyle(.segmented)
                            .disabled(playAgainstBot)

                            ForEach(0..<playerCount, id: \.self) { index in
                                if playAgainstBot && index == 1 {
                                    Label(botDifficulty.botName, systemImage: "cpu")
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(12)
                                        .background(.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 12))
                                } else {
                                    PlayerNameField(number: index + 1, text: $playerNames[index], profiles: profiles.profiles)
                                }
                            }

                            Picker("Prvi baca", selection: $startingPlayerIndex) {
                                ForEach(0..<playerCount, id: \.self) { index in
                                    Text(playAgainstBot && index == 1
                                         ? botDifficulty.botName
                                         : (playerNames[index].isEmpty ? "Igrač \(index + 1)" : playerNames[index])).tag(index)
                                }
                            }
                            .onChange(of: playerCount) { _, count in
                                if startingPlayerIndex >= count { startingPlayerIndex = 0 }
                            }
                        }

                        Toggle(isOn: $doubleOut) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Double out").fontWeight(.semibold)
                                Text("Poslednja strelica mora biti double")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .tint(DartPalette.red)

                        VStack(alignment: .leading, spacing: 10) {
                            SectionTitle("LEGOVI PO SETU — PRVI DO")
                            Picker("Legovi za pobedu", selection: $legsToWin) {
                                Text("1 leg").tag(1)
                                Text("2 lega").tag(2)
                                Text("3 lega").tag(3)
                            }
                            .pickerStyle(.segmented)
                        }

                        VStack(alignment: .leading, spacing: 10) {
                            SectionTitle("SETOVI — PRVI DO")
                            Picker("Setovi za pobedu", selection: $setsToWin) {
                                Text("1 set").tag(1)
                                Text("2 seta").tag(2)
                                Text("3 seta").tag(3)
                            }
                            .pickerStyle(.segmented)
                        }

                        Button {
                            let names = (0..<playerCount).map { index in
                                playAgainstBot && index == 1
                                    ? botDifficulty.botName
                                    : clean(playerNames[index], fallback: "Igrač \(index + 1)")
                            }
                            SetupPreferencesStore.save(SetupPreferences(
                                gameType: gameType,
                                playerCount: playerCount,
                                playerNames: playerNames,
                                startingPlayerIndex: startingPlayerIndex,
                                doubleOut: doubleOut,
                                legsToWin: legsToWin
                                , setsToWin: setsToWin
                            ))
                            start(gameType, names, doubleOut, legsToWin, setsToWin, startingPlayerIndex, playAgainstBot ? botDifficulty : nil)
                        } label: {
                            Label("Započni partiju", systemImage: "play.fill")
                                .font(.headline)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(DartPalette.red)
                        .controlSize(.large)
                    }
                    .padding(24)
                    .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 24))
                    .frame(maxWidth: 520)
                }
                .padding(28)
                .frame(maxWidth: .infinity)
            }
        }
        .toolbar {
            ToolbarItem(placement: .secondaryAction) {
                Button("Profili", systemImage: "person.2") { showProfiles = true }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Istorija", systemImage: "clock.arrow.circlepath") { showHistory = true }
            }
        }
        .sheet(isPresented: $showHistory) {
            HistoryView()
                .historySheetSizing()
        }
        .sheet(isPresented: $showProfiles) { PlayerProfilesView().appSheetSizing() }
        .sheet(isPresented: $showCricket) { CricketSetupView().appSheetSizing() }
        .sheet(isPresented: $showTraining) { TrainingHubView().appSheetSizing() }
        .sheet(isPresented: $showPartyGames) { PartyGamesView(initialMode: partyGameMode).appSheetSizing() }
        .sheet(isPresented: $showCup) { CupRootView().appSheetSizing() }
    }

    private func clean(_ name: String, fallback: String) -> String {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? fallback : value
    }

    private func homeModeLabel(_ title: LocalizedStringKey, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.subheadline.bold())
            .lineLimit(1)
            .minimumScaleFactor(0.72)
            .frame(maxWidth: .infinity, minHeight: 26)
    }
}

private struct HistoryView: View {
    @ObservedObject private var history = MatchHistoryStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClear = false

    var body: some View {
        NavigationStack {
            Group {
                if history.matches.isEmpty {
                    ContentUnavailableView(
                        "Nema odigranih mečeva",
                        systemImage: "scope",
                        description: Text("Završeni mečevi i statistika pojaviće se ovde.")
                    )
                } else {
                    List {
                        Section("UKUPNA STATISTIKA") {
                            ForEach(history.careerStats) { stats in
                                CareerStatsRow(stats: stats)
                            }
                        }

                        Section("MEČEVI") {
                            ForEach(history.matches) { match in
                                MatchHistoryRow(match: match)
                                    .swipeActions {
                                        Button("Obriši", systemImage: "trash", role: .destructive) {
                                            history.delete(id: match.id)
                                        }
                                    }
                            }
                        }
                    }
                    .listRowBackground(Color.white.opacity(0.045))
                    .scrollContentBackground(.hidden)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppBackground())
            .navigationTitle("Istorija")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Gotovo") { dismiss() }
                }
                if !history.matches.isEmpty {
                    ToolbarItem(placement: .primaryAction) {
                        Button("Obriši", systemImage: "trash", role: .destructive) { confirmClear = true }
                    }
                }
            }
            .confirmationDialog("Obrisati kompletnu istoriju?", isPresented: $confirmClear) {
                Button("Obriši istoriju", role: .destructive) { history.clear() }
                Button("Otkaži", role: .cancel) {}
            }
            .alert("Greška pri čuvanju", isPresented: Binding(
                get: { history.lastSaveError != nil },
                set: { if !$0 { history.lastSaveError = nil } }
            )) {
                Button("U redu") { history.lastSaveError = nil }
            } message: {
                Text(history.lastSaveError ?? String(localized: "Nepoznata greška"))
            }
        }
    }
}

private struct CareerStatsRow: View {
    let stats: PlayerCareerStats

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "person.crop.circle.fill")
                .font(.title2)
                .foregroundStyle(DartPalette.red)
            VStack(alignment: .leading, spacing: 3) {
                Text(stats.name).fontWeight(.semibold)
                Text("\(stats.matches) mečeva · prosek \(stats.average, specifier: "%.1f") · 180: \(stats.maximums) · checkout \(stats.highestCheckout)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(spacing: 0) {
                Text("\(stats.wins)").font(.title2.bold()).monospacedDigit()
                Text("POBEDE").font(.system(size: 8, weight: .bold)).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
        .listRowBackground(Color.white.opacity(0.045))
    }
}

private struct MatchHistoryRow: View {
    let match: MatchRecord
    @State private var exportKind: MatchExportKind?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(match.gameScore) · \(match.doubleOut ? "DOUBLE OUT" : "STRAIGHT OUT")")
                        .font(.caption.bold()).foregroundStyle(.secondary)
                    if match.effectiveStatus == .completed {
                        Text("Pobednik: \(match.winnerName)").font(.headline)
                    } else {
                        Label("Prekinuta partija", systemImage: "pause.circle.fill")
                            .font(.headline).foregroundStyle(DartPalette.gold)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    Text(match.playedAt, format: .dateTime.day().month().hour().minute())
                        .font(.caption).foregroundStyle(.secondary)
                    Button { exportKind = .text } label: {
                        Label("Podeli", systemImage: "square.and.arrow.up")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Podeli rezultat")
                    Menu("Izvoz", systemImage: "square.and.arrow.down") {
                        Button("PDF zapisnik", systemImage: "doc.richtext") { exportKind = .pdf }
                        Button("CSV statistika", systemImage: "tablecells") { exportKind = .csv }
                        Button("Kartica kao slika", systemImage: "photo") { exportKind = .image }
                    }
                    .labelStyle(.iconOnly)
                    .menuStyle(.borderlessButton)
                }
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 8)], spacing: 8) {
                ForEach(match.players) { player in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(player.name).fontWeight(.semibold).lineLimit(1)
                            if player.isBot == true {
                                Image(systemName: "cpu").foregroundStyle(DartPalette.gold)
                                    .accessibilityLabel("Virtuelni protivnik")
                            }
                            Spacer()
                            Text("\(player.legs)").font(.title3.bold()).monospacedDigit()
                        }
                        Text("Prosek \(player.average, specifier: "%.1f") · F9 \(player.firstNineAverage ?? 0, specifier: "%.1f") · CO \(player.checkoutPercentage ?? 0, specifier: "%.0f")%")
                            .font(.caption2).foregroundStyle(.secondary)
                        Text("100+ \(player.tonPlus ?? 0) · 140+ \(player.tonFortyPlus ?? 0) · 180 \(player.maximums ?? 0) · CO max \(player.highestCheckout ?? 0)")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    .padding(10)
                    .background(.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 10))
                }
            }
        }
        .padding(.vertical, 6)
        .sheet(item: $exportKind) { kind in
            MatchExportPreviewView(match: match, kind: kind)
        }
    }
}

struct GameView: View {
    private enum InputMode: CaseIterable, Identifiable {
        case darts, visit, remaining, board
        var id: Self { self }
        var title: String {
            switch self {
            case .darts: String(localized: "Strelice")
            case .visit: String(localized: "Zbir runde")
            case .remaining: String(localized: "Preostalo")
            case .board: String(localized: "Meta")
            }
        }
    }

    private enum CheckoutDisplay: CaseIterable, Identifiable {
        case text, board
        var id: Self { self }
        var title: String { self == .text ? String(localized: "Tekst") : String(localized: "Meta") }
    }

    @ObservedObject var store: GameStore
    let close: () -> Void
    @State private var showExitConfirmation = false
    @State private var inputMode: InputMode = .darts
    @State private var quickScore = ""
    @State private var quickDarts = 3
    @State private var quickFinishedOnDouble = false
    @State private var quickError: String?
    @State private var remainingScore = ""
    @State private var checkoutDisplay: CheckoutDisplay = .text

    var body: some View {
        ZStack {
            AppBackground()
            GeometryReader { proxy in
                let wide = proxy.size.width >= 780
                Group {
                    if wide {
                        HStack(alignment: .top, spacing: 20) {
                            scorePanel.frame(maxWidth: 420)
                            inputPanel
                        }
                    } else {
                        ScrollView {
                            VStack(spacing: 14) {
                                scorePanel
                                inputPanel
                            }
                        }
                    }
                }
                .padding(wide ? 24 : 14)
            }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Završi", systemImage: "xmark") { showExitConfirmation = true }
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Undo", systemImage: "arrow.uturn.backward") { store.undo() }
                    .disabled(!store.canUndo || store.isBotTurn)
            }
        }
        .confirmationDialog("Završiti trenutnu partiju?", isPresented: $showExitConfirmation) {
            Button("Završi i sačuvaj kao prekinutu", role: .destructive) {
                store.abandonMatch()
                close()
            }
            Button("Otkaži", role: .cancel) {}
        }
        .alert(resultTitle, isPresented: winnerPresented) {
            if !store.isMatchOver {
                Button("Sledeći leg") { store.nextLeg() }
            } else {
                Button("Revanš") { store.rematch() }
            }
            Button("Nova partija") { close() }
        } message: {
            Text(matchSummary)
        }
        .onAppear {
            IdleTimerManager.shared.settingsChanged(enabled: UsabilitySettingsStore.shared.preferences.keepScreenAwake)
            IdleTimerManager.shared.setGameActive(true)
        }
        .onDisappear { IdleTimerManager.shared.setGameActive(false) }
    }

    private var winnerName: String {
        guard let index = store.winnerIndex else { return "" }
        return store.players[index].name
    }

    private var resultTitle: String {
        if store.isMatchOver { return String(localized: "Meč je osvojio \(winnerName)!") }
        if let index = store.winnerIndex, store.players[index].legs >= store.legsToWin { return String(localized: "Set za \(winnerName)!") }
        return String(localized: "Leg za \(winnerName)!")
    }

    private var matchSummary: String {
        let legs = store.players.map { "\($0.setCount)S/\($0.legs)L" }.joined(separator: " : ")
        let averages = store.players
            .map { "\($0.name): \(String(format: "%.1f", $0.threeDartAverage))" }
            .joined(separator: "  ·  ")
        return String(localized: "Setovi/legovi: \(legs)\nProsek: \(averages)")
    }

    private var winnerPresented: Binding<Bool> {
        Binding(get: { store.winnerIndex != nil }, set: { _ in })
    }

    private var scorePanel: some View {
        VStack(spacing: 12) {
            HStack {
                Label("\(store.gameType.rawValue)", systemImage: "scope")
                    .font(.headline).foregroundStyle(.secondary)
                Spacer()
                Text(store.doubleOut ? "DOUBLE OUT" : "STRAIGHT OUT")
                    .font(.caption2.bold()).foregroundStyle(DartPalette.red)
            }

            ForEach(Array(store.players.enumerated()), id: \.element.id) { index, player in
                PlayerScoreCard(player: player, active: index == store.activePlayerIndex)
            }

            VStack(spacing: 8) {
                Text(store.message ?? "RUNDA  \(store.turnTotal)")
                    .font(.caption.bold()).foregroundStyle(store.message == nil ? Color.secondary : DartPalette.red)
                HStack(spacing: 10) {
                    ForEach(0..<3, id: \.self) { index in
                        Text(index < store.darts.count ? store.darts[index].label : "—")
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10))
                    }
                }
            }
            .padding(14)
            .background(.black.opacity(0.22), in: RoundedRectangle(cornerRadius: 16))

            if let hint = store.checkoutHint {
                VStack(spacing: 12) {
                    HStack {
                        Image(systemName: "lightbulb.fill").foregroundStyle(DartPalette.cream)
                        Text("CHECKOUT").font(.caption2.bold()).foregroundStyle(.secondary)
                        Spacer()
                        Picker("Prikaz checkouta", selection: $checkoutDisplay) {
                            ForEach(CheckoutDisplay.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 190)
                    }
                    if checkoutDisplay == .text {
                        Text(hint)
                            .font(.headline.monospacedDigit())
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        CheckoutDartboardView(hint: hint)
                    }
                }
                .padding(14)
                .background(DartPalette.cream.opacity(0.10), in: RoundedRectangle(cornerRadius: 16))
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 22))
    }

    private var inputPanel: some View {
        VStack(spacing: 12) {
            Picker("Način unosa", selection: $inputMode) {
                ForEach(InputMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)

            if inputMode == .darts {
                dartInput
            } else if inputMode == .visit {
                quickVisitInput
            } else if inputMode == .remaining {
                remainingInput
            } else {
                DartboardInputView(store: store)
            }
        }
        .padding(18)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 22))
        .disabled(store.isTransitioning || store.isBotTurn)
    }

    private var dartInput: some View {
        VStack(spacing: 12) {
            Picker("Množilac", selection: $store.selectedMultiplier) {
                ForEach(DartMultiplier.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
                ForEach(1...20, id: \.self) { number in
                    DartButton(title: "\(number)", accent: buttonAccent) { store.throwDart(segment: number) }
                }
            }

            HStack(spacing: 8) {
                DartButton(title: "MISS", accent: .gray) { store.throwDart(segment: 0) }
                DartButton(title: store.selectedMultiplier == .double ? "BULL 50" : "BULL 25", accent: DartPalette.green) {
                    store.throwDart(segment: 25)
                }
            }
        }
    }

    private var quickVisitInput: some View {
        VStack(spacing: 12) {
            Text(quickScore.isEmpty ? "0" : quickScore)
                .font(.system(size: 52, weight: .black, design: .rounded))
                .monospacedDigit()
                .frame(maxWidth: .infinity, minHeight: 64)

            Picker("Broj strelica", selection: $quickDarts) {
                Text("1 strelica").tag(1)
                Text("2 strelice").tag(2)
                Text("3 strelice").tag(3)
            }
            .pickerStyle(.segmented)

            if store.doubleOut && Int(quickScore) == store.activePlayer.score {
                Toggle("Završeno double-om", isOn: $quickFinishedOnDouble)
                    .tint(DartPalette.green)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(1...9, id: \.self) { digit in
                    DartButton(title: "\(digit)", accent: DartPalette.offWhite) { appendDigit(digit) }
                }
                DartButton(title: "C", accent: DartPalette.red) {
                    quickScore = ""
                    quickError = nil
                }
                DartButton(title: "0", accent: DartPalette.offWhite) { appendDigit(0) }
                DartButton(title: "⌫", accent: .gray) {
                    if !quickScore.isEmpty { quickScore.removeLast() }
                    quickError = nil
                }
            }

            if let quickError {
                Text(quickError).font(.caption).foregroundStyle(DartPalette.red)
            }

            Button {
                let total = Int(quickScore) ?? 0
                quickError = store.enterVisit(total: total, dartsUsed: quickDarts, finishedOnDouble: quickFinishedOnDouble)
                if quickError == nil {
                    quickScore = ""
                    quickDarts = 3
                    quickFinishedOnDouble = false
                }
            } label: {
                Text("Potvrdi rundu")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
            }
            .buttonStyle(.borderedProminent)
            .tint(DartPalette.green)
        }
    }

    private var remainingInput: some View {
        VStack(spacing: 12) {
            Text(remainingScore.isEmpty ? "—" : remainingScore)
                .font(.system(size: 52, weight: .black, design: .rounded))
                .monospacedDigit()
                .frame(maxWidth: .infinity, minHeight: 64)

            Text("Trenutno: \(store.activePlayer.score)")
                .font(.caption)
                .foregroundStyle(.secondary)

            Picker("Broj strelica", selection: $quickDarts) {
                Text("1 strelica").tag(1)
                Text("2 strelice").tag(2)
                Text("3 strelice").tag(3)
            }
            .pickerStyle(.segmented)

            if store.doubleOut && Int(remainingScore) == 0 {
                Toggle("Završeno double-om", isOn: $quickFinishedOnDouble)
                    .tint(DartPalette.green)
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(1...9, id: \.self) { digit in
                    DartButton(title: "\(digit)", accent: DartPalette.offWhite) { appendRemainingDigit(digit) }
                }
                DartButton(title: "C", accent: DartPalette.red) { remainingScore = ""; quickError = nil }
                DartButton(title: "0", accent: DartPalette.offWhite) { appendRemainingDigit(0) }
                DartButton(title: "⌫", accent: .gray) {
                    if !remainingScore.isEmpty { remainingScore.removeLast() }
                    quickError = nil
                }
            }

            if let quickError { Text(quickError).font(.caption).foregroundStyle(DartPalette.red) }

            Button {
                guard let remaining = Int(remainingScore) else {
                    quickError = String(localized: "Unesi preostali rezultat.")
                    return
                }
                quickError = store.enterRemaining(remaining, dartsUsed: quickDarts, finishedOnDouble: quickFinishedOnDouble)
                if quickError == nil {
                    remainingScore = ""
                    quickDarts = 3
                    quickFinishedOnDouble = false
                }
            } label: {
                Text("Potvrdi preostali rezultat")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
            }
            .buttonStyle(.borderedProminent)
            .tint(DartPalette.green)
        }
    }

    private func appendDigit(_ digit: Int) {
        let candidate = quickScore + String(digit)
        guard let value = Int(candidate), value <= 180 else {
            quickError = String(localized: "Maksimalan rezultat runde je 180.")
            return
        }
        quickScore = candidate
        quickError = nil
    }

    private func appendRemainingDigit(_ digit: Int) {
        let candidate = remainingScore + String(digit)
        guard let value = Int(candidate), value <= store.activePlayer.score else {
            quickError = String(localized: "Rezultat ne može biti veći od \(store.activePlayer.score).")
            return
        }
        remainingScore = candidate
        quickError = nil
    }

    private var buttonAccent: Color {
        switch store.selectedMultiplier {
        case .single: DartPalette.offWhite
        case .double: DartPalette.green
        case .triple: DartPalette.red
        }
    }
}

private struct PlayerScoreCard: View {
    let player: Player
    let active: Bool
    @ScaledMetric(relativeTo: .largeTitle) private var scoreSize = 48

    var body: some View {
        HStack(spacing: 14) {
            Circle()
                .fill(active ? DartPalette.red : Color.secondary.opacity(0.25))
                .frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(player.name).font(.headline).lineLimit(1)
                    if player.botDifficulty != nil {
                        Image(systemName: "cpu").foregroundStyle(DartPalette.gold)
                            .accessibilityLabel("Virtuelni protivnik")
                    }
                }
                Text("SET \(player.setCount) · LEG \(player.legs) · AVG \(player.threeDartAverage, specifier: "%.1f") · F9 \(player.firstNineAverage, specifier: "%.1f") · CO \(player.checkoutPercentage, specifier: "%.0f")%")
                    .font(.caption2.bold())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            Spacer()
            Text("\(player.score)")
                .font(.system(size: scoreSize, weight: .black, design: .rounded))
                .monospacedDigit()
        }
        .padding(16)
        .background(active ? DartPalette.red.opacity(0.13) : DartPalette.ink.opacity(0.18), in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(active ? DartPalette.red.opacity(0.75) : .clear, lineWidth: 1.5))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(player.name), rezultat \(player.score), \(player.setCount) setova, \(player.legs) legova")
        .accessibilityValue(active ? "Na potezu" : "Čeka")
    }
}

private struct DartButton: View {
    let title: String
    let accent: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(.title3, design: .rounded, weight: .bold))
                .foregroundStyle(accent == DartPalette.offWhite ? .primary : accent)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(accent.opacity(accent == DartPalette.offWhite ? 0.07 : 0.15), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(accent.opacity(0.3), lineWidth: 1))
        .accessibilityLabel(title)
        .accessibilityHint("Unesi pogodak")
    }
}

private struct PlayerNameField: View {
    let number: Int
    @Binding var text: String
    var profiles: [PlayerProfile] = []

    private var selectedProfile: PlayerProfile? {
        profiles.first { $0.name.caseInsensitiveCompare(text) == .orderedSame }
    }

    var body: some View {
        HStack {
            if let selectedProfile {
                ProfileAvatarView(profile: selectedProfile, size: 30)
            } else {
                Image(systemName: "person.fill").foregroundStyle(number == 1 ? DartPalette.red : DartPalette.green)
            }
            TextField("Igrač \(number)", text: $text)
                .textFieldStyle(.plain)
                .font(.headline)
            if !profiles.isEmpty {
                Menu("Izaberi profil", systemImage: "chevron.down") {
                    ForEach(profiles) { profile in
                        Button { text = profile.name } label: {
                            Label(profile.name, systemImage: profile.avatarSymbol ?? "person.fill")
                        }
                    }
                }
                .labelStyle(.iconOnly)
            }
        }
        .padding(14)
        .background(.black.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct SectionTitle: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }
    var body: some View { Text(text).font(.caption.bold()).foregroundStyle(.secondary) }
}

struct AppBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        LinearGradient(
            colors: colorScheme == .dark
                ? [DartPalette.ink, DartPalette.darkRed.opacity(0.48)]
                : [DartPalette.offWhite, DartPalette.cream.opacity(0.52)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }
}

private extension View {
    @ViewBuilder
    func historySheetSizing() -> some View {
        #if os(macOS)
        frame(minWidth: 720, idealWidth: 820, minHeight: 580, idealHeight: 700)
        #else
        presentationDetents([.large])
        #endif
    }


    @ViewBuilder
    func appSheetSizing() -> some View {
        #if os(macOS)
        frame(minWidth: 700, idealWidth: 960, minHeight: 600, idealHeight: 760)
        #else
        presentationDetents([.large])
            .presentationDragIndicator(.visible)
        #endif
    }
}

#Preview {
    ContentView()
        .frame(minWidth: 390, minHeight: 700)
}
