import SwiftUI
#if os(iOS)
import UIKit
#endif

@MainActor private var isTablet: Bool {
    #if os(iOS)
    UIDevice.current.userInterfaceIdiom == .pad
    #else
    false
    #endif
}

private struct TabletKeyHeight: EnvironmentKey {
    static let defaultValue: CGFloat = 44
}

private extension EnvironmentValues {
    var tabletKeyHeight: CGFloat {
        get { self[TabletKeyHeight.self] }
        set { self[TabletKeyHeight.self] = newValue }
    }
}

private func localizedPercentage(_ value: Double) -> String {
    value.formatted(.percent.scale(1).precision(.fractionLength(0)))
}

private func localizedDecimal(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(1)))
}

@MainActor var usesFullScreens: Bool {
    #if os(macOS)
    true
    #else
    isTablet
    #endif
}

// macOS pushes onto the window's stack. Each iOS presentation owns its stack.
struct ScreenStack<Content: View>: View {
    @ViewBuilder let content: () -> Content
    var body: some View {
        #if os(macOS)
        content()
        #else
        NavigationStack { content() }
        #endif
    }
}

extension View {
    @ViewBuilder func appScreen<Destination: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Destination) -> some View {
        #if os(macOS)
        navigationDestination(isPresented: isPresented) {
            content().navigationBarBackButtonHidden()
        }
        #elseif os(iOS)
        if usesFullScreens {
            fullScreenCover(isPresented: isPresented, content: content)
        } else {
            sheet(isPresented: isPresented, content: content)
        }
        #else
        sheet(isPresented: isPresented, content: content)
        #endif
    }

    @ViewBuilder func appScreen<Item: Identifiable, Destination: View>(item: Binding<Item?>, @ViewBuilder content: @escaping (Item) -> Destination) -> some View {
        #if os(macOS)
        navigationDestination(isPresented: Binding(get: { item.wrappedValue != nil }, set: {
            if !$0 { item.wrappedValue = nil }
        })) {
            if let value = item.wrappedValue {
                content(value).navigationBarBackButtonHidden()
            }
        }
        #elseif os(iOS)
        if usesFullScreens {
            fullScreenCover(item: item, content: content)
        } else {
            sheet(item: item, content: content)
        }
        #else
        sheet(item: item, content: content)
        #endif
    }
}

extension ToolbarItemPlacement {
    @MainActor static var screenBack: Self {
        #if os(macOS)
        .navigation
        #else
        usesFullScreens ? .topBarLeading : .cancellationAction
        #endif
    }
}

// These destinations are also reachable via standard NavigationLinks on iPhone.
private struct DetailBack: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    @ViewBuilder func body(content: Content) -> some View {
        if usesFullScreens {
            content.navigationBarBackButtonHidden()
                .toolbar {
                    ToolbarItem(placement: .screenBack) { ScreenBack { dismiss() } }
                }
        } else {
            content
        }
    }
}

extension View {
    func detailBack() -> some View { modifier(DetailBack()) }
}

struct ScreenBack: View {
    var fallback: LocalizedStringKey = "Gotovo"
    var confirm: Bool = false
    var action: () -> Void
    @State private var asking = false

    var body: some View {
        if usesFullScreens {
            Button {
                if confirm { asking = true } else { action() }
            } label: {
                Label("Nazad", systemImage: "chevron.backward")
            }
            .labelStyle(.titleAndIcon)
            .keyboardShortcut("[", modifiers: .command)
            .confirmationDialog("Odbaciti nesačuvane izmene?", isPresented: $asking, titleVisibility: .visible) {
                Button("Odbaci", role: .destructive, action: action)
                Button("Otkaži", role: .cancel) {}
            }
        } else {
            Button(fallback, action: action)
        }
    }
}

struct ContentView: View {
    @State private var game: GameStore?
    @State private var resumableGame: GameStore? = ActiveGameStore.load().flatMap(GameStore.init(saved:))
    @State private var showSetup = false
    @State private var showUsabilitySettings = false
    @ObservedObject private var usability = UsabilitySettingsStore.shared
    @State private var fromSetup = false

    var body: some View {
        NavigationStack {
            primaryContent
                .appScreen(isPresented: $showUsabilitySettings) { UsabilitySettingsView().appSheetSizing() }
        }
        .preferredColorScheme(usability.preferences.theme.colorScheme)
        .tint(DartPalette.red)
        .onReceive(NotificationCenter.default.publisher(for: .dartICloudDataDidChange)) { notification in
            let key = notification.userInfo?["key"] as? String
            if key == "dart-counter.active-game.v1", let saved = ActiveGameStore.load() {
                if game != nil { game = GameStore(saved: saved) }
                else { resumableGame = GameStore(saved: saved) }
            } else if key == WatchBridge.key {
                WatchBridge.applyPendingVisit(to: game ?? resumableGame)
            }
        }
        .onAppear { WatchBridge.applyPendingVisit(to: game ?? resumableGame) }
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: .dartWatchVisitReceived)) { notification in
            guard let data = notification.object as? Data else { return }
            WatchBridge.applyReceivedData(data, to: game ?? resumableGame)
        }
        #endif
    }

    private var resumeAction: (() -> Void)? {
        guard usesFullScreens, resumableGame != nil else { return nil }
        return { resumeGame() }
    }

    @ViewBuilder
    private var primaryContent: some View {
        if let game {
            GameView(store: game, pause: pauseGame, close: finishGame)
        } else if showSetup {
            SetupView(resume: resumeAction, cancel: { showSetup = false }, start: startGame)
        } else {
            WelcomeView(
                resumableGame: resumableGame,
                newGame: { showSetup = true },
                resumeGame: resumeGame,
                settings: { showUsabilitySettings = true }
            )
        }
    }

    private func startGame(_ type: GameType, _ names: [String], _ doubleOut: Bool, _ legsToWin: Int, _ setsToWin: Int, _ startingPlayerIndex: Int, _ botDifficulty: BotDifficulty?) {
        if usesFullScreens { resumableGame?.pauseForNavigation() }
        fromSetup = true
        game = GameStore(gameType: type, playerNames: names, doubleOut: doubleOut, legsToWin: legsToWin, setsToWin: setsToWin, startingPlayerIndex: startingPlayerIndex, botDifficulty: botDifficulty)
        resumableGame = nil
        showSetup = false
    }

    private func resumeGame() {
        fromSetup = showSetup
        showSetup = false
        if usesFullScreens { resumableGame?.resumeAfterNavigation() }
        game = resumableGame
        resumableGame = nil
    }

    private func finishGame() {
        if !usesFullScreens, let game, game.isMatchOver, let winnerIndex = game.winnerIndex {
            CupTournamentStore.shared.completeActiveMatch(winnerName: game.players[winnerIndex].name)
        }
        ActiveGameStore.clear()
        game = nil
    }

    private func pauseGame() {
        game?.pauseForNavigation()
        resumableGame = game
        game = nil
        showSetup = fromSetup
    }

}

private struct WelcomeView: View {
    let resumableGame: GameStore?
    let newGame: () -> Void
    let resumeGame: () -> Void
    let settings: () -> Void

    @ObservedObject private var history = MatchHistoryStore.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false
    @State private var showHistory = false
    @State private var showProfiles = false
    @State private var showCareer = false
    @State private var showStatistics = false
    @State private var showOtherModes = false
    @State private var selectedMode: OtherMode?

    private enum OtherMode: Int, Identifiable {
        case cup, cricket, training, highscore, shanghai, killer
        var id: Int { rawValue }
    }

    var body: some View {
        GeometryReader { window in
            ScrollView {
                welcomeLayout
                    .frame(maxWidth: .infinity, minHeight: window.size.height)
                    .opacity(appeared ? 1 : 0)
            }
        }
        .background { AppBackground().environment(\.colorScheme, .dark) }
        .environment(\.colorScheme, .dark)
        .onAppear {
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) {
                appeared = true
            }
        }
        #if os(iOS) || os(visionOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .appScreen(item: $selectedMode) { mode in
            Group {
                switch mode {
                case .cup: CupRootView()
                case .cricket: CricketSetupView()
                case .training: TrainingHubView()
                case .highscore: PartyGamesView(initialMode: 0)
                case .shanghai: PartyGamesView(initialMode: 1)
                case .killer: PartyGamesView(initialMode: 2)
                }
            }
            .appSheetSizing()
        }
        .appScreen(isPresented: $showHistory) { HistoryView().historySheetSizing() }
        .appScreen(isPresented: $showProfiles) { PlayerProfilesView().appSheetSizing() }
        .appScreen(isPresented: $showCareer) { CareerView().appSheetSizing() }
        .appScreen(isPresented: $showStatistics) { StatisticsDashboardView().appSheetSizing() }
    }

    @ViewBuilder
    private var welcomeLayout: some View {
        #if os(macOS)
        HStack(alignment: .center, spacing: 32) {
            brandPanel.frame(maxWidth: .infinity)
            actionPanel.frame(maxWidth: .infinity)
        }
        .padding(32)
        #else
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 42) {
                brandPanel.frame(maxWidth: 430)
                actionPanel.frame(maxWidth: 520)
            }
            .frame(minWidth: 760)
            VStack(spacing: 18) {
                brandPanel
                actionPanel
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 20)
        .frame(maxWidth: 1040)
        #endif
    }

    private var brandPanel: some View {
        VStack(spacing: 12) {
            Image("BrandIcon")
                .resizable()
                .scaledToFit()
                .frame(width: isTablet ? 180 : 128, height: isTablet ? 180 : 128)
                .clipShape(RoundedRectangle(cornerRadius: 29, style: .continuous))
                .accessibilityHidden(true)

            VStack(spacing: 7) {
                Text("DartScore Ultima")
                    .font(.system(.title, design: .rounded, weight: .heavy))
                    .accessibilityAddTraits(.isHeader)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.72)
                Text("Rezultat. Trening. Takmičenje.")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
            }

        }
        .padding(16)
    }

    private var actionPanel: some View {
        VStack(spacing: 12) {
            if let resumableGame {
                Button(action: feedback(resumeGame)) {
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(spacing: 6) {
                                Label("Nastavi partiju", systemImage: "play.fill")
                                    .font(isTablet ? .title3.bold() : .subheadline.bold())
                                    .frame(maxWidth: isTablet ? .infinity : nil)
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 44)
                            .foregroundStyle(.white)
                            .background(DartPalette.darkRed, in: RoundedRectangle(cornerRadius: 12))
                            Text(verbatim: "\(resumableGame.gameType.rawValue)")
                                .font(.caption.bold())
                                .foregroundStyle(.white.opacity(0.85))
                        }
                        .frame(maxWidth: .infinity)
                        ForEach(resumableGame.players) { player in
                            HStack(alignment: .firstTextBaseline) {
                                Text(verbatim: player.name).multilineTextAlignment(.leading)
                                Spacer(minLength: 8)
                                Text(player.score, format: .number).bold().monospacedDigit()
                            }
                            .font(.subheadline)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(Color.black.opacity(0.48), in: RoundedRectangle(cornerRadius: 16))
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(DartPalette.red.opacity(0.65), lineWidth: 1))
                    .contentShape(RoundedRectangle(cornerRadius: 16))
                }
                .buttonStyle(.plain)
                .accessibilityElement(children: .combine)
            }

            newGameButton.sportsButton(prominent: resumableGame == nil)
                .tint(DartPalette.green)

            otherModes

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                welcomeAction("Profili", icon: "person.crop.circle", accent: Color(red: 0.45, green: 0.78, blue: 1), action: { showProfiles = true })
                welcomeAction("Istorija", icon: "clock.arrow.circlepath", accent: .orange, action: { showHistory = true })
                welcomeAction("Statistika", icon: "chart.xyaxis.line", accent: .mint, action: { showStatistics = true })
                welcomeAction("Podešavanja", icon: "gearshape", accent: Color(white: 0.86), action: settings)
            }

            welcomeAction("Karijera", icon: "trophy.fill", accent: DartPalette.cream, featured: true) { showCareer = true }

            Divider()
            HStack {
                Label("Odigrane partije", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.white.opacity(0.85))
                Spacer()
                Text("\(history.matches.count)").font(.subheadline.bold()).monospacedDigit()
            }
            .font(.caption)
        }
        .padding(18)
        .sportsSurface(radius: 20)
    }

    private var otherModes: some View {
        VStack(spacing: 10) {
            Button(action: feedback {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                    showOtherModes.toggle()
                }
            }) {
                HStack {
                    Image(systemName: "square.grid.2x2").foregroundStyle(DartPalette.gold)
                    Text("Drugi režimi").font(.subheadline.bold())
                    Spacer()
                    Image(systemName: showOtherModes ? "chevron.up" : "chevron.down")
                        .font(.caption.bold()).accessibilityHidden(true)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
            }
            .sportsButton()
            .accessibilityLabel("Drugi režimi")
            .accessibilityAddTraits(showOtherModes ? .isSelected : [])

            if showOtherModes {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                    modeButton("Kup", icon: "trophy.fill", mode: .cup)
                    modeButton("Cricket", icon: "number.circle.fill", mode: .cricket)
                    modeButton("Trening", icon: "figure.archery", mode: .training)
                    modeButton("Highscore", icon: "chart.bar.fill", mode: .highscore)
                    modeButton("Shanghai", icon: "star.circle.fill", mode: .shanghai)
                    modeButton("Killer", icon: "bolt.circle.fill", mode: .killer)
                }
            }
        }
    }

    private func modeButton(_ title: LocalizedStringKey, icon: String, mode: OtherMode) -> some View {
        Button(action: feedback { selectedMode = mode }) {
            VStack(spacing: 5) {
                Image(systemName: icon).font(.title3).foregroundStyle(DartPalette.gold)
                Text(title).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: 46)
        }
        .sportsButton()
        .accessibilityLabel(Text(title))
        .help(title)
    }

    private var newGameButton: some View {
        Button(action: feedback(newGame)) {
            Label("Nova partija", systemImage: "plus")
                .font(isTablet ? .title3.bold() : .headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
        }
        .controlSize(.large)
    }

    private func welcomeAction(_ title: LocalizedStringKey, icon: String, accent: Color,
                               featured: Bool = false, action: @escaping () -> Void) -> some View {
        let tint = featured ? DartPalette.gold : accent
        return Button(action: feedback(action)) {
            Label {
                Text(title).foregroundStyle(.white)
            } icon: {
                Image(systemName: icon).foregroundStyle(accent)
            }
            .font(.subheadline.bold())
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .sportsButton(prominent: false)
        .background {
            Capsule().fill(LinearGradient(
                colors: [tint.opacity(featured ? 0.32 : 0.15), tint.opacity(featured ? 0.14 : 0.08)],
                startPoint: .topLeading, endPoint: .bottomTrailing))
        }
        .overlay {
            Capsule().strokeBorder(tint.opacity(featured ? 0.72 : 0.38), lineWidth: 1)
                .shadow(color: tint.opacity(featured ? 0.42 : 0), radius: 5)
                .allowsHitTesting(false)
        }
    }

    private func feedback(_ action: @escaping () -> Void) -> () -> Void {
        {
            FeedbackManager.shared.play(.selection)
            action()
        }
    }
}

private struct SetupView: View {
    @Environment(\.colorScheme) private var scheme
    private var selectionColor: Color {
        isTablet && scheme == .light ? DartPalette.darkGreen : DartPalette.green
    }

    @State private var gameType: GameType = .fiveOhOne
    @State private var playerCount = 2
    @State private var playerNames = Array(repeating: "", count: 4)
    @State private var startingPlayerIndex = 0
    @State private var doubleOut = true
    @State private var legsToWin = 2
    @State private var setsToWin = 1
    @State private var playAgainstBot = false
    @State private var botDifficulty: BotDifficulty = .beginner
    @ObservedObject private var profiles = PlayerProfileStore.shared

    let resume: (() -> Void)?
    @State private var replaceGame = false
    let cancel: () -> Void
    let start: (GameType, [String], Bool, Int, Int, Int, BotDifficulty?) -> Void

    init(resume: (() -> Void)?, cancel: @escaping () -> Void, start: @escaping (GameType, [String], Bool, Int, Int, Int, BotDifficulty?) -> Void) {
        self.resume = resume
        self.cancel = cancel
        self.start = start
        guard let saved = SetupPreferencesStore.load() else { return }
        let safeCount = min(4, max(1, saved.playerCount))
        var names = saved.playerNames
        while names.count < 4 { names.append("") }
        names = Array(names.prefix(4)).enumerated().map { index, name in
            Self.isGeneratedPlayerName(name, number: index + 1) ? "" : name
        }
        _gameType = State(initialValue: saved.gameType)
        _playerCount = State(initialValue: safeCount)
        _playerNames = State(initialValue: names)
        _startingPlayerIndex = State(initialValue: min(saved.startingPlayerIndex, safeCount - 1))
        _doubleOut = State(initialValue: saved.doubleOut)
        _legsToWin = State(initialValue: min(3, max(1, saved.legsToWin)))
        _setsToWin = State(initialValue: min(3, max(1, saved.setsToWin ?? 1)))
    }

    var body: some View {
        ZStack {
            AppBackground()
            if usesFullScreens {
                GeometryReader { proxy in
                    ScrollView {
                        setupContent(split: proxy.size.width >= 1000 && proxy.size.width > proxy.size.height)
                            .frame(minHeight: proxy.size.height)
                    }
                }
            } else {
                ScrollView { setupContent(split: false) }
            }
        }
        .toolbar {
            ToolbarItem(placement: .screenBack) {
                if usesFullScreens {
                    ScreenBack(action: cancel)
                } else {
                    Button("Nazad", systemImage: "chevron.backward", action: cancel)
                }
            }
            ToolbarItem(placement: .principal) {
                Text("Nova partija").font(.headline)
            }
        }
        .confirmationDialog("Zameniti sačuvanu partiju?", isPresented: $replaceGame, titleVisibility: .visible) {
            Button("Nova partija", role: .destructive, action: startConfiguredGame)
            Button("Otkaži", role: .cancel) {}
        }
    }

    @ViewBuilder private var gameChoices: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle("IGRA")
            Picker("Igra", selection: $gameType) {
                ForEach(GameType.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }

    @ViewBuilder private var playerChoices: some View {
        VStack(alignment: .leading, spacing: 9) {
                SectionTitle("IGRAČI")
                Toggle(isOn: $playAgainstBot) {
                    Label("Virtuelni protivnik", systemImage: "cpu")
                        .font(.subheadline)
                }
                .toggleStyle(.switch)
                .accessibilityLabel("Virtuelni protivnik")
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

            if !playAgainstBot {
                Picker("Broj igrača", selection: $playerCount) {
                        ForEach(1...4, id: \.self) { count in
                            Text("\(count)").tag(count)
                        }
                    }
                    .pickerStyle(.segmented)
            }

            VStack(spacing: 8) {
                ForEach(0..<playerCount, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 0) {
                        Group {
                        if playAgainstBot && index == 1 {
                            Label(botDifficulty.botName, systemImage: "cpu")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(.black.opacity(isTablet && scheme == .light ? 0.04 : 0.16), in: RoundedRectangle(cornerRadius: 12))
                        } else {
                            PlayerNameField(number: index + 1, text: $playerNames[index], profiles: profiles.profiles)
                        }
                        }
                        .frame(minHeight: 56)
                        Button {
                            startingPlayerIndex = index
                        } label: {
                            Label("Prvi baca", systemImage: startingPlayerIndex == index ? "checkmark.circle.fill" : "circle")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .padding(.horizontal, 14)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(startingPlayerIndex == index ? selectionColor : Color.secondary)
                        .accessibilityAddTraits(startingPlayerIndex == index ? .isSelected : [])
                    }
                    .background(.black.opacity(isTablet && scheme == .light ? 0.04 : 0.16), in: RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(startingPlayerIndex == index ? selectionColor.opacity(0.7) : Color.clear, lineWidth: 1))
                }
            }
            .onChange(of: playerCount) { _, count in
                        if startingPlayerIndex >= count { startingPlayerIndex = 0 }
            }
        }
    }

    @ViewBuilder private var matchRules: some View {
        Divider().padding(.vertical, 4)
        Toggle(isOn: $doubleOut) {
            Label("Double out", systemImage: "scope").fontWeight(.semibold)
        }
                .tint(DartPalette.red)

        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 7) {
                    SectionTitle("LEGOVI")
                    Picker("Legovi za pobedu", selection: $legsToWin) {
                        Text("1 leg").tag(1)
                        Text("2 lega").tag(2)
                        Text("3 lega").tag(3)
                    }
                    .pickerStyle(.segmented)
            }

            VStack(alignment: .leading, spacing: 7) {
                    SectionTitle("SETOVI")
                    Picker("Setovi za pobedu", selection: $setsToWin) {
                        Text("1 set").tag(1)
                        Text("2 seta").tag(2)
                        Text("3 seta").tag(3)
                    }
                    .pickerStyle(.segmented)
            }
        }
    }

    @ViewBuilder private var startButton: some View {
        if let resume {
            Button("Nastavi partiju", systemImage: "play.fill", action: resume)
                .sportsButton(prominent: true).tint(DartPalette.green)
        }
        Button {
            if resume != nil { replaceGame = true } else { startConfiguredGame() }
        } label: {
                    Label("Započni partiju", systemImage: "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                }
                .sportsButton(prominent: true)
                .tint(DartPalette.red)
                .controlSize(.large)
    }

    private func setupContent(split: Bool) -> some View {
        VStack(spacing: 12) {
            VStack(spacing: 13) {
                if split {
                    HStack(alignment: .top, spacing: 28) {
                        VStack(spacing: 18) {
                            gameChoices
                            matchRules
                        }
                        Divider()
                        playerChoices
                    }
                } else {
                    gameChoices
                    playerChoices
                    matchRules
                }
                startButton
            }
            .padding(16)
            .sportsSurface(radius: 22)
            .frame(maxWidth: split ? 1080 : 560)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
    }

    private func startConfiguredGame() {
        let names = (0..<playerCount).map { index in
            playAgainstBot && index == 1
                ? botDifficulty.botName
                : clean(playerNames[index], fallback: String(localized: "Igrač \(index + 1)"))
        }
        SetupPreferencesStore.save(SetupPreferences(
            gameType: gameType,
            playerCount: playerCount,
            playerNames: playerNames,
            startingPlayerIndex: startingPlayerIndex,
            doubleOut: doubleOut,
            legsToWin: legsToWin,
            setsToWin: setsToWin
        ))
        start(gameType, names, doubleOut, legsToWin, setsToWin, startingPlayerIndex, playAgainstBot ? botDifficulty : nil)
    }

    private func clean(_ name: String, fallback: String) -> String {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? fallback : value
    }

    private static func isGeneratedPlayerName(_ name: String, number: Int) -> Bool {
        let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let generatedNames = [
            "Igrač \(number)", "Player \(number)", "Spieler \(number)", "玩家 \(number)", "玩家\(number)"
        ]
        return generatedNames.contains { $0.caseInsensitiveCompare(value) == .orderedSame }
    }

}

private struct HistoryView: View {
    @State private var selectedMode: MatchMode?
    @ObservedObject private var history = MatchHistoryStore.shared
    @Environment(\.dismiss) private var dismiss
    private struct Export: Identifiable {
        let match: MatchRecord
        let kind: MatchExportKind
        var id: UUID { match.id }
    }
    @State private var export: Export?
    @State private var confirmClear = false
    var showsCloseButton = true

    var body: some View {
        ScreenStack {
            VStack(spacing: 0) {
                ModePicker(selection: $selectedMode).padding(.horizontal)
                if let selectedMode {
                    ModeSyncNotice()
                    ModeHistory(mode: selectedMode)
                } else {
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
                                        MatchHistoryRow(match: match) { export = Export(match: match, kind: $0) }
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
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppBackground())
            .navigationTitle("Istorija")
            .appScreen(item: $export) { MatchExportPreviewView(match: $0.match, kind: $0.kind) }
            .toolbar {
                if showsCloseButton {
                    ToolbarItem(placement: .screenBack) {
                        ScreenBack { dismiss() }
                    }
                }
                if selectedMode == nil && !history.matches.isEmpty {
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
    let export: (MatchExportKind) -> Void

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
                    Button { export(.text) } label: {
                        Label("Podeli", systemImage: "square.and.arrow.up")
                            .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Podeli rezultat")
                    Menu("Izvoz", systemImage: "square.and.arrow.down") {
                        Button("PDF zapisnik", systemImage: "doc.richtext") { export(.pdf) }
                        Button("CSV statistika", systemImage: "tablecells") { export(.csv) }
                        Button("Kartica kao slika", systemImage: "photo") { export(.image) }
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
                        Text(verbatim: "Average \(localizedDecimal(player.average)) · F9 \(localizedDecimal(player.firstNineAverage ?? 0)) · CO \(localizedPercentage(player.checkoutPercentage ?? 0))")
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
    }
}

struct GameView: View {
    @State private var scoreboardOnly = false
    @Environment(\.colorScheme) private var scheme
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
    let pause: () -> Void
    let close: () -> Void
    @State private var showExitConfirmation = false
    @State private var inputMode: InputMode = .darts
    @State private var quickScore = ""
    @State private var quickDarts = 3
    @State private var quickFinishedOnDouble = false
    @State private var quickError: String?
    @State private var remainingScore = ""
    @State private var checkoutDisplay: CheckoutDisplay = .text

    private var showsCheckoutBoardOption: Bool {
        #if os(iOS)
        UIDevice.current.userInterfaceIdiom != .phone
        #else
        true
        #endif
    }

    var body: some View {
        ZStack {
            AppBackground()
            GeometryReader { proxy in
                let wide = proxy.size.width >= 780
                Group {
                    if isTablet || scoreboardOnly {
                        tabletGame(proxy.size)
                    } else if wide {
                        HStack(alignment: .top, spacing: 20) {
                            scorePanel.frame(maxWidth: 420)
                            inputPanel(compact: false)
                        }
                    } else {
                        ViewThatFits(in: .vertical) {
                            compactGameLayout
                            ScrollView { compactGameLayout }
                        }
                    }
                }
                .padding(isTablet ? 0 : (wide ? 24 : 14))
            }
        }
        .toolbar {
            ToolbarItem(placement: .screenBack) {
                if usesFullScreens {
                    ScreenBack {
                        if scoreboardOnly { scoreboardOnly = false } else { pause() }
                    }
                } else {
                    Button("Završi", systemImage: "xmark") { showExitConfirmation = true }
                }
            }
            if usesFullScreens && !scoreboardOnly {
                ToolbarItem(placement: .principal) {
                    Button("Semafor", systemImage: "rectangle.split.2x1") { scoreboardOnly = true }
                        .labelStyle(.titleAndIcon)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Završi", systemImage: "stop.circle") { showExitConfirmation = true }
                        .labelStyle(.titleAndIcon)
                }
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

    private func tabletGame(_ size: CGSize) -> some View {
        let horizontal = size.width >= 870 && size.width > size.height
        let margin: CGFloat = size.width < 600 ? 10 : 20
        let reservedHeight: CGFloat = horizontal ? 210 : (store.players.count > 2 ? 680 : 620)
        let keyHeight = min(80, max(48, (size.height - reservedHeight) / 5))
        return Group {
            if scoreboardOnly {
                ScrollView {
                    tabletScores(columns: size.width >= 650 ? 2 : 1, size: size)
                        .frame(minHeight: max(0, size.height - 2 * margin))
                }
            } else if horizontal {
                HStack(alignment: .top, spacing: 20) {
                    ScrollView {
                        tabletScores(columns: 1, size: size)
                    }
                    .frame(width: min(540, size.width * 0.41))
                    if inputMode == .board {
                        inputPanel(compact: true)
                    } else {
                        ScrollView { inputPanel(compact: false) }
                    }
                }
            } else if inputMode == .board {
                let columns = size.width >= 510 ? 2 : 1
                let scores = tabletScores(columns: columns, size: size)
                VStack(spacing: 12) {
                    // Reserve room for the target even with large text or a checkout diagram.
                    ViewThatFits(in: .vertical) {
                        scores.fixedSize(horizontal: false, vertical: true)
                        ScrollView { scores }
                    }
                    .frame(maxHeight: size.height * 0.44)
                    inputPanel(compact: true)
                        .frame(maxHeight: .infinity)
                }
            } else {
                ScrollView {
                    VStack(spacing: 16) {
                        tabletScores(columns: size.width >= 510 ? 2 : 1, size: size)
                        inputPanel(compact: size.width < 600)
                    }
                }
            }
        }
        .environment(\.tabletKeyHeight, keyHeight)
        .padding(margin)
    }

    private func tabletScores(columns: Int, size: CGSize) -> some View {
        let count = min(columns, max(1, store.players.count))
        let rows = (store.players.count + count - 1) / count
        let large = scoreboardOnly || (rows <= 2 && store.players.count <= 2)
        let compactSize: CGFloat = count == 2 ? min(80, size.width * 0.09) : 54
        let scoreSize: CGFloat = scoreboardOnly ? min(180, size.width / CGFloat(count) * 0.32)
            : large ? min(108, size.width * 0.115, size.height * 0.125) : compactSize
        return VStack(spacing: 12) {
            HStack {
                Label(store.gameType.title, systemImage: "scope")
                Spacer()
                Text(store.doubleOut ? "DOUBLE OUT" : "STRAIGHT OUT")
            }
            .font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: count), spacing: 12) {
                ForEach(Array(store.players.enumerated()), id: \.element.id) { index, player in
                    tabletPlayer(player, active: index == store.activePlayerIndex, scoreSize: scoreSize, large: large)
                }
            }
            VStack(spacing: 10) {
                if let message = store.message {
                    Text(message).foregroundStyle(tabletRed)
                } else {
                    Text("Rezultat runde: \(store.turnTotal)")
                }
                HStack {
                    ForEach(0..<3, id: \.self) { index in
                        tabletVisitSlot(index)
                    }
                }
                if let hint = store.checkoutHint {
                    HStack {
                        Label("CHECKOUT", systemImage: "lightbulb.fill")
                            .font(.caption.bold())
                        Spacer()
                        if !scoreboardOnly {
                            checkoutDisplayPicker.labelsHidden().frame(maxWidth: 155)
                        }
                    }
                    if scoreboardOnly || checkoutDisplay == .text {
                        Text(hint).font(.system(size: scoreboardOnly ? 54 : 30, weight: .bold, design: .rounded))
                            .lineLimit(1).minimumScaleFactor(0.5)
                    } else {
                        CheckoutDartboardView(hint: hint).frame(maxHeight: 220)
                    }
                }
            }
            .font(.headline)
            .padding(14)
            .sportsSurface(radius: 18)
        }
    }

    private func tabletVisitSlot(_ index: Int) -> some View {
        let recorded = index < store.darts.count
        let current = index == store.darts.count && !store.isTransitioning && store.winnerIndex == nil
        let accent = recorded ? DartPalette.green : DartPalette.red
        let shape = RoundedRectangle(cornerRadius: 12)
        return Text(recorded ? store.darts[index].label : "—")
            .font(.system(scoreboardOnly ? .largeTitle : .title2, design: .rounded, weight: .bold))
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(recorded || current ? accent.opacity(0.24) : Color.primary.opacity(0.07), in: shape)
            .overlay(shape.strokeBorder(recorded || current ? accent : .clear, lineWidth: current ? 2.5 : 1.5))
            .accessibilityAddTraits(current ? .isSelected : [])
    }

    private var tabletRed: Color { scheme == .light ? DartPalette.darkRed : .pink }

    private func tabletPlayer(_ player: Player, active: Bool, scoreSize: CGFloat, large: Bool) -> some View {
        let layout = large ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if player.botDifficulty != nil { Image(systemName: "cpu") }
                    Text(player.name).font(.title3.bold()).lineLimit(1)
                    Spacer(minLength: 0)
                    if active {
                        Label("Na potezu", systemImage: "arrowtriangle.right.fill")
                            .font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundStyle(.white).padding(7)
                            .background(DartPalette.darkRed, in: Capsule())
                    }
                }
                .frame(minHeight: 30)
                Text(verbatim: "SET \(player.setCount)   LEG \(player.legs)   AVG \(localizedDecimal(player.threeDartAverage))")
                    .font(.subheadline.bold()).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
                if large && !scoreboardOnly {
                    Text(verbatim: "F9 \(localizedDecimal(player.firstNineAverage))   CO \(localizedPercentage(player.checkoutPercentage))")
                        .font(.footnote.weight(.medium))
                }
            }
            Text(verbatim: "\(player.score)")
                .font(.system(size: scoreSize, weight: .black, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                .layoutPriority(1)
        }
        .padding(large ? 16 : 10)
        .background(active ? DartPalette.red.opacity(0.12) : Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 20))
        .sportsSurface(radius: 20)
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(active ? DartPalette.red : .primary.opacity(0.14), lineWidth: active ? 3 : 1))
        .accessibilityElement(children: .combine)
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
                        Image(systemName: "lightbulb.fill").foregroundStyle(DartPalette.green)
                        Text("CHECKOUT").font(.caption2.bold()).foregroundStyle(.secondary)
                        Spacer()
                        if showsCheckoutBoardOption {
                            checkoutDisplayPicker.frame(maxWidth: 190)
                        }
                    }
                    if !showsCheckoutBoardOption || checkoutDisplay == .text {
                        Text(hint)
                            .font(.headline.monospacedDigit())
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else {
                        CheckoutDartboardView(hint: hint)
                    }
                }
                .padding(14)
                .background(DartPalette.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 16))
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .sportsSurface(radius: 22)
    }

    private var compactGameLayout: some View {
        VStack(spacing: 8) {
            compactScorePanel
            inputPanel(compact: true)
        }
    }

    private var compactScorePanel: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Label("\(store.gameType.rawValue)", systemImage: "scope")
                    .font(.caption.bold()).foregroundStyle(.secondary)
                Text(store.doubleOut ? "DOUBLE OUT" : "STRAIGHT OUT")
                    .font(.caption2.bold()).foregroundStyle(DartPalette.red)
                Spacer()
                Text("SET \(store.activePlayer.setCount + 1) · LEG \(store.activePlayer.legs + 1)")
                    .font(.caption2.bold()).foregroundStyle(.secondary)
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(Array(store.players.enumerated()), id: \.element.id) { index, player in
                    CompactPlayerScoreCard(player: player, active: index == store.activePlayerIndex)
                }
            }

            HStack(spacing: 7) {
                Text(store.message ?? "RUNDA \(store.turnTotal)")
                    .font(.caption2.bold())
                    .foregroundStyle(store.message == nil ? Color.secondary : DartPalette.red)
                    .frame(minWidth: 62, alignment: .leading)
                ForEach(0..<3, id: \.self) { index in
                    Text(index < store.darts.count ? store.darts[index].label : "—")
                        .font(.system(.subheadline, design: .rounded, weight: .bold))
                        .frame(maxWidth: .infinity, minHeight: 34)
                        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                }
            }

            if let hint = store.checkoutHint {
                HStack(spacing: 8) {
                    Image(systemName: "lightbulb.fill").foregroundStyle(DartPalette.green)
                    if !showsCheckoutBoardOption || checkoutDisplay == .text {
                        Text(hint).font(.subheadline.monospacedDigit().bold()).lineLimit(1)
                    } else {
                        CheckoutDartboardView(hint: hint).frame(maxHeight: 150)
                    }
                    Spacer(minLength: 4)
                    if showsCheckoutBoardOption {
                        checkoutDisplayPicker.labelsHidden().frame(width: 106)
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(DartPalette.green.opacity(0.10), in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding(10)
        .sportsSurface(radius: 18)
    }

    private var checkoutDisplayPicker: some View {
        Picker("Prikaz checkouta", selection: $checkoutDisplay) {
            ForEach(CheckoutDisplay.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
    }

    private func inputPanel(compact: Bool) -> some View {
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
                DartboardInputView(store: store, fitsPanel: isTablet)
            }
        }
        .padding(compact ? 10 : 18)
        .sportsSurface(radius: compact ? 18 : 22)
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
            .sportsButton(prominent: true)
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
            .sportsButton(prominent: true)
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

private struct CompactPlayerScoreCard: View {
    let player: Player
    let active: Bool

    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 5) {
                Circle()
                    .fill(active ? DartPalette.red : Color.secondary.opacity(0.35))
                    .frame(width: 7, height: 7)
                Text(player.name).font(.caption.bold()).lineLimit(1)
                if player.botDifficulty != nil { Image(systemName: "cpu").font(.caption2).foregroundStyle(DartPalette.gold) }
                Spacer(minLength: 0)
            }
            Text("\(player.score)")
                .font(.system(size: 38, weight: .black, design: .rounded))
                .monospacedDigit().minimumScaleFactor(0.72)
            Text("S \(player.setCount) · L \(player.legs) · AVG \(player.threeDartAverage, specifier: "%.1f")")
                .font(.caption2.bold()).foregroundStyle(.secondary)
                .lineLimit(1).minimumScaleFactor(0.65)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .frame(maxWidth: .infinity)
        .background(active ? DartPalette.red.opacity(0.14) : DartPalette.ink.opacity(0.18), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(active ? DartPalette.red.opacity(0.8) : .clear, lineWidth: 1.25))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(player.name), rezultat \(player.score), \(player.setCount) setova, \(player.legs) legova")
        .accessibilityValue(active ? "Na potezu" : "Čeka")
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
                Text(verbatim: "SET \(player.setCount) · LEG \(player.legs) · AVG \(localizedDecimal(player.threeDartAverage)) · F9 \(localizedDecimal(player.firstNineAverage)) · CO \(localizedPercentage(player.checkoutPercentage))")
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
    @Environment(\.tabletKeyHeight) private var keyHeight
    @Environment(\.colorScheme) private var scheme

    private var keyColor: Color {
        if accent == DartPalette.offWhite { return .primary }
        guard isTablet, scheme == .light else { return accent }
        if accent == DartPalette.green { return DartPalette.darkGreen }
        if accent == DartPalette.red { return DartPalette.darkRed }
        return .primary
    }

    let title: String
    let accent: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(isTablet ? .title : .title3, design: .rounded, weight: .bold))
                .foregroundStyle(keyColor)
                .frame(maxWidth: .infinity, minHeight: keyHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background((isTablet ? keyColor : accent).opacity(accent == DartPalette.offWhite ? 0.07 : 0.15), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke((isTablet ? keyColor : accent).opacity(isTablet ? 0.18 : 0.3), lineWidth: 1))
        .accessibilityLabel(title)
        .accessibilityHint("Unesi pogodak")
    }
}

private struct PlayerNameField: View {
    @Environment(\.colorScheme) private var scheme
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
            TextField("Igrač \(number)", text: $text, prompt: isTablet ? Text("Igrač \(number)").foregroundColor(.secondary) : nil)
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
        .background(isTablet && scheme == .light ? Color.white.opacity(0.9) : .black.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct SectionTitle: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }
    var body: some View { Text(text).font(.caption.bold()).foregroundStyle(.secondary) }
}

private extension View {
    @ViewBuilder func historySheetSizing() -> some View {
        if usesFullScreens { self } else { presentationDetents([.large]) }
    }

    @ViewBuilder func appSheetSizing() -> some View {
        if usesFullScreens { self } else {
            presentationDetents([.large]).presentationDragIndicator(.visible)
        }
    }
}

#Preview {
    ContentView()
        .frame(minWidth: 390, minHeight: 700)
}
