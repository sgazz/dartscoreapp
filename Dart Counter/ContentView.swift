import SwiftUI
#if os(iOS)
import UIKit
#endif

@MainActor var isTablet: Bool {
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
        NavigationStack { content().matchPresentation() }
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
                .matchPresentation()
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

#if os(macOS)
private struct MacWelcomeButton: ButtonStyle {
    let tint: Color
    var featured = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background {
                // Keep a dark base even while macOS resolves the launch appearance.
                Capsule().fill(Color(red: 0.09, green: 0.10, blue: 0.13))
                    .overlay(Capsule().fill(tint.opacity(configuration.isPressed ? 0.34 : (featured ? 0.22 : 0.12))))
            }
            .overlay(Capsule().strokeBorder(tint.opacity(featured ? 0.8 : 0.5), lineWidth: 1))
            .contentShape(Capsule())
    }
}
#endif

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
    #if os(macOS)
    @AppStorage("mac.showOtherModes") private var showOtherModes = true
    #else
    @State private var showOtherModes = false
    #endif
    @State private var selectedMode: OtherMode?

    private enum OtherMode: Int, Identifiable {
        case cup, cricket, training, highscore, shanghai, killer
        var id: Int { rawValue }
    }

    var body: some View {
        GeometryReader { window in
            ScrollView {
                Group {
                    if isTablet { tabletHome(window.size) } else { welcomeLayout }
                }
                    .frame(maxWidth: .infinity, minHeight: window.size.height)
                    .opacity(isTablet || appeared ? 1 : 0)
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
            VStack(spacing: 20) {
                brandPanel
                resumePanel
            }.frame(maxWidth: 400)
            actionPanel.frame(maxWidth: 700)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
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

    private var welcomeMac: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }

    private var brandPanel: some View {
        VStack(spacing: 12) {
            Image("BrandIcon")
                .resizable()
                .scaledToFit()
                #if os(macOS)
                .frame(width: 206, height: 206)
                #else
                .frame(width: isTablet ? 180 : 128, height: isTablet ? 180 : 128)
                #endif
                .clipShape(RoundedRectangle(cornerRadius: 29, style: .continuous))
                .accessibilityHidden(true)

            VStack(spacing: 7) {
                Text("DartScore Ultima")
                    .font(.system(usesFullScreens ? .largeTitle : .title, design: .rounded, weight: .heavy))
                    .accessibilityAddTraits(.isHeader)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.72)
                Text("Rezultat. Trening. Takmičenje.")
                    .font(usesFullScreens ? .title3 : .subheadline.weight(.medium))
                    .foregroundStyle(.white.opacity(0.85))
                    .multilineTextAlignment(.center)
            }

        }
        .padding(16)
    }

    @ViewBuilder private var resumePanel: some View {
        if let resumableGame {
            Button(action: feedback(resumeGame)) {
                VStack(alignment: .leading, spacing: 10) {
                    VStack(spacing: 6) {
                            Label("Nastavi partiju", systemImage: "play.fill")
                                #if os(macOS)
                                .font(.system(size: 18, weight: .bold))
                                #else
                                .font(isTablet ? .title3.bold() : .subheadline.bold())
                                #endif
                                .frame(maxWidth: isTablet ? .infinity : nil)
                                .padding(.horizontal, 12)
                                .frame(minHeight: 44)
                        .foregroundStyle(.white)
                        .background(DartPalette.darkRed, in: RoundedRectangle(cornerRadius: 12))
                        Text(verbatim: "\(resumableGame.gameType.rawValue)")
                            .font(welcomeMac ? .title3.bold() : .caption.bold())
                            .foregroundStyle(.white.opacity(0.85))
                    }
                    .frame(maxWidth: .infinity)
                    ForEach(resumableGame.players) { player in
                        HStack(alignment: .firstTextBaseline) {
                            Text(verbatim: player.name).multilineTextAlignment(.leading)
                            Spacer(minLength: 8)
                            Text(player.score, format: .number).bold().monospacedDigit()
                                .font(isTablet ? .title2 : .scoreBody)
                        }
                        .font(.scoreBody)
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
    }

    @Environment(\.dynamicTypeSize) private var type

    private var modeGrid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: isTablet && type.isAccessibilitySize ? 1 : 3), spacing: 8) {
            modeButton("Kup", icon: "trophy.fill", mode: .cup)
            modeButton("Cricket", icon: "number.circle.fill", mode: .cricket)
            modeButton("Trening", icon: "figure.archery", mode: .training)
            modeButton("Highscore", icon: "chart.bar.fill", mode: .highscore)
            modeButton("Shanghai", icon: "star.circle.fill", mode: .shanghai)
            modeButton("Killer", icon: "bolt.circle.fill", mode: .killer)
        }
    }

    @ViewBuilder private var libraryLinks: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: isTablet && type.isAccessibilitySize ? 1 : 2), spacing: 12) {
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
            Text("\(history.matches.count)").font(welcomeMac ? .system(size: 19, weight: .bold) : .subheadline.bold()).monospacedDigit()
        }
        .font(.scoreNote)
    }

    @State private var homePage = 0

    private func tabletHome(_ size: CGSize) -> some View {
        let wide = size.width >= 850 && size.width > size.height && type <= .xxLarge
        let layout = wide ? AnyLayout(HStackLayout(spacing: 28)) : AnyLayout(VStackLayout(spacing: 18))
        let playerRows = resumableGame?.players.count ?? 0
        let stackedHeight: CGFloat = playerRows == 0 ? 860 : (playerRows <= 2 ? 1010 : 1110)
        let pages = !type.isAccessibilitySize && (
            size.width < 600 || (!wide && size.height < stackedHeight) || size.height < 600
        )
        return VStack(spacing: 12) {
            if pages {
                ModeSegments(labels: ["IGRA", "Režimi igre", "Više"], choice: $homePage, height: 50)
            }
            layout {
                if !pages || homePage == 0 {
                    VStack(spacing: 16) {
                        if (wide || size.height >= 1190) && (resumableGame == nil || (wide && size.height >= 810)) {
                            brandPanel
                        } else {
                            HStack(spacing: 16) {
                                Image("BrandIcon").resizable().frame(width: 68, height: 68)
                                    .clipShape(RoundedRectangle(cornerRadius: 16)).accessibilityHidden(true)
                                Text("DartScore Ultima").sportsScore(.title).accessibilityAddTraits(.isHeader)
                            }
                        }
                        resumePanel
                        newGameButton.sportsButton(prominent: true).tint(DartPalette.darkGreen)
                    }
                    .frame(maxWidth: wide ? 440 : .infinity)
                }
                if !pages || homePage != 0 {
                    VStack(spacing: 14) {
                        if pages && homePage == 1 {
                            modeGrid
                        } else if !pages && size.width >= 600 && !type.isAccessibilitySize {
                            Label("Režimi igre", systemImage: "square.grid.2x2")
                                .font(.scoreHeading).foregroundStyle(DartPalette.cream)
                                .frame(maxWidth: .infinity, alignment: .leading).accessibilityAddTraits(.isHeader)
                            modeGrid
                        } else if !pages {
                            otherModes
                        }
                        if !pages { Divider() }
                        if !pages || homePage == 2 {
                            libraryLinks
                            HubButton().foregroundStyle(.white).buttonStyle(.plain)
                        }
                    }
                    .padding(20).sportsSurface(radius: 26)
                }
            }
        }
        .padding(size.width < 600 ? 12 : 24)
        .frame(maxWidth: wide ? 1280 : 880)
    }

    private var actionPanel: some View {
        VStack(spacing: 12) {
            #if !os(macOS)
            resumePanel
            #endif

            #if os(macOS)
            newGameButton
                .buttonStyle(.plain)
                .foregroundStyle(.white)
                .frame(minHeight: 54)
                .background(DartPalette.darkGreen, in: Capsule())
                .overlay(Capsule().strokeBorder(DartPalette.green, lineWidth: 2))
            #else
            newGameButton.sportsButton(prominent: resumableGame == nil)
                .tint(DartPalette.green)
            #endif

            otherModes
            HubButton().foregroundStyle(.white).buttonStyle(.plain)

            libraryLinks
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
                    Text(isTablet ? "Režimi igre" : "Drugi režimi").font(usesFullScreens ? .system(size: 21, weight: .bold) : .subheadline.bold())
                    Spacer()
                    Image(systemName: showOtherModes ? "chevron.up" : "chevron.down")
                        .font(usesFullScreens ? .title3.bold() : .caption.bold()).accessibilityHidden(true)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: usesFullScreens ? 52 : 44)
                .contentShape(Rectangle())
            }
            #if os(macOS)
            .buttonStyle(MacWelcomeButton(tint: DartPalette.gold))
            #else
            .sportsButton()
            #endif
            .accessibilityLabel(Text(isTablet ? "Režimi igre" : "Drugi režimi"))
            .accessibilityAddTraits(showOtherModes ? .isSelected : [])

            if showOtherModes {
                modeGrid
            }
        }
    }

    private func modeButton(_ title: LocalizedStringKey, icon: String, mode: OtherMode) -> some View {
        Button(action: feedback { selectedMode = mode }) {
            VStack(spacing: 5) {
                Image(systemName: icon).font(isTablet ? .title2.weight(.semibold) : (usesFullScreens ? .system(size: 28, weight: .semibold) : .title3)).foregroundStyle(DartPalette.gold)
                Text(title).font(isTablet ? .headline : (usesFullScreens ? .system(size: 20, weight: .bold, design: .rounded) : .caption.bold())).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity, minHeight: isTablet ? 60 : (usesFullScreens ? 78 : 46))
        }
        #if os(macOS)
        .buttonStyle(MacWelcomeButton(tint: DartPalette.gold))
        #else
        .sportsButton()
        #endif
        .accessibilityLabel(Text(title))
        .help(title)
    }

    private var newGameButton: some View {
        Button(action: feedback(newGame)) {
            Label("Nova partija", systemImage: "plus")
                #if os(macOS)
                .font(.system(size: 22, weight: .bold))
                #else
                .font(isTablet ? .title3.bold() : .headline)
                #endif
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
                Image(systemName: icon).foregroundStyle(welcomeMac ? .white : accent)
            }
            .font(welcomeMac ? .system(size: 19, weight: .bold) : (isTablet ? .headline : .subheadline.bold()))
            .frame(maxWidth: .infinity, minHeight: isTablet ? 50 : 44)
        }
        #if os(macOS)
        .buttonStyle(MacWelcomeButton(tint: tint, featured: featured))
        #else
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
        #endif
    }

    private func feedback(_ action: @escaping () -> Void) -> () -> Void {
        {
            FeedbackManager.shared.play(.selection)
            action()
        }
    }
}

private struct SetupView: View {
    @Environment(\.dynamicTypeSize) private var type
    @State private var showPlayers = false
    @Environment(\.colorScheme) private var scheme
    private var selectionColor: Color {
        usesFullScreens && scheme == .light ? DartPalette.darkGreen : DartPalette.green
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
            #if os(macOS)
            ScrollView {
                VStack(spacing: 22) {
                    Label("Nova partija", systemImage: "scope")
                        .font(.system(size: 32, weight: .heavy, design: .rounded))
                    HStack(alignment: .top, spacing: 20) {
                        VStack(alignment: .leading, spacing: 18) {
                            gameChoices
                            matchRules
                            startButton
                        }
                        .padding(22).frame(maxWidth: .infinity).sportsSurface()
                        playerChoices.padding(22).frame(maxWidth: .infinity).sportsSurface()
                    }
                }
                .frame(maxWidth: 1240).padding(24).frame(maxWidth: .infinity)
            }
            #else
            if usesFullScreens {
                GeometryReader { proxy in
                    let split = proxy.size.width >= 820 && proxy.size.width > proxy.size.height && type <= .xxLarge
                    let steps = !split && (proxy.size.height < 850 || type > .xLarge)
                    VStack(spacing: 12) {
                        if steps {
                            Picker("Nova partija", selection: $showPlayers) {
                                Text("IGRA").tag(false)
                                Text("IGRAČI").tag(true)
                            }.pickerStyle(.segmented).padding(.horizontal)
                        }
                        ScrollView {
                            Group {
                                if steps {
                                    VStack(spacing: 16) {
                                        if showPlayers { playerChoices }
                                        else { gameChoices; matchRules }
                                    }.padding(20).sportsSurface().padding(.horizontal)
                                } else {
                                    setupContent(split: split)
                                }
                            }.frame(minHeight: max(0, proxy.size.height - (steps ? 160 : (resume == nil ? 108 : 174))))
                        }
                        VStack {
                            if steps && !showPlayers {
                                Button { showPlayers = true } label: {
                                    Label("IGRAČI", systemImage: "arrow.forward").frame(maxWidth: .infinity, minHeight: 44)
                                }.sportsButton(prominent: true)
                            } else { startButton }
                        }.frame(maxWidth: 640).padding(.horizontal).padding(.bottom, 8)
                    }
                }
            } else {
                ScrollView { setupContent(split: false) }
            }
            #endif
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
                Text("Nova partija").font(.scoreHeading)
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
            #if os(macOS)
            macSegments(GameType.allCases, selection: $gameType) { $0.title }
            #else
            Picker("Igra", selection: $gameType) {
                ForEach(GameType.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            #endif
        }
    }

    @ViewBuilder private var playerChoices: some View {
        VStack(alignment: .leading, spacing: 9) {
                SectionTitle("IGRAČI")
                Toggle(isOn: $playAgainstBot) {
                    Label("Virtuelni protivnik", systemImage: "cpu")
                        .font(.scoreBody)
                }
                .toggleStyle(.switch)
                .accessibilityLabel("Virtuelni protivnik")
                        .tint(DartPalette.red)
                        .onChange(of: playAgainstBot) { _, enabled in
                            if enabled { playerCount = 2; startingPlayerIndex = min(startingPlayerIndex, 1) }
                        }

            #if os(macOS)
            if playAgainstBot {
                macSegments(BotDifficulty.allCases, selection: $botDifficulty) { $0.title }
                    .accessibilityLabel("Nivo bota")
            } else {
                macSegments(Array(1...4), selection: $playerCount) { String($0) }
                    .accessibilityLabel("Broj igrača")
            }
            #else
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

            #endif
            VStack(spacing: 8) {
                ForEach(0..<playerCount, id: \.self) { index in
                    let row = isTablet && type <= .xLarge
                        ? AnyLayout(HStackLayout(spacing: 4))
                        : AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                    row {
                        Group {
                        if playAgainstBot && index == 1 {
                            Label(botDifficulty.botName, systemImage: "cpu")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(.black.opacity(usesFullScreens && scheme == .light ? 0.04 : 0.16), in: RoundedRectangle(cornerRadius: 12))
                        } else {
                            PlayerNameField(number: index + 1, text: $playerNames[index], profiles: profiles.profiles)
                        }
                        }
                        .frame(minHeight: 56)
                        Button {
                            startingPlayerIndex = index
                        } label: {
                            Label("Prvi baca", systemImage: startingPlayerIndex == index ? "checkmark.circle.fill" : "circle")
                                .font(.scoreNote.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                .padding(.horizontal, 14)
                                .fixedSize(horizontal: isTablet && type <= .xLarge, vertical: false)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(startingPlayerIndex == index ? selectionColor : Color.secondary)
                        .accessibilityAddTraits(startingPlayerIndex == index ? .isSelected : [])
                    }
                    .background(.black.opacity(usesFullScreens && scheme == .light ? 0.04 : 0.16), in: RoundedRectangle(cornerRadius: 12))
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

        #if os(macOS)
        SectionTitle("LEGOVI")
        macSegments(Array(1...3), selection: $legsToWin) { String($0) }
            .accessibilityLabel("Legovi za pobedu")
        SectionTitle("SETOVI")
        macSegments(Array(1...3), selection: $setsToWin) { String($0) }
            .accessibilityLabel("Setovi za pobedu")
        #else
        let layout = isTablet ? AnyLayout(VStackLayout(alignment: .leading, spacing: 16)) : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        layout {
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
        #endif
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
                        .font(.scoreHeading)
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
                    HStack(alignment: .center, spacing: 28) {
                        VStack(spacing: 18) {
                            gameChoices
                            matchRules
                        }
                        Divider().frame(maxHeight: 390)
                        playerChoices
                    }
                } else {
                    gameChoices
                    playerChoices
                    matchRules
                }
                if !isTablet { startButton }
            }
            .padding(16)
            .sportsSurface(radius: 22)
            .frame(maxWidth: split ? 1280 : (isTablet ? 720 : 560))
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

    @State private var showTotals = false

    private var tabletHistory: some View {
        VStack {
            Picker("Istorija", selection: $showTotals) {
                Text("MEČEVI").tag(false)
                Text("UKUPNA STATISTIKA").tag(true)
            }.matchPicker().padding(.horizontal).frame(minHeight: 48)
            if showTotals {
                let totals = history.careerStats
                MatchPages(count: totals.count, rowHeight: 112) { range in
                    List(totals[range]) { CareerStatsRow(stats: $0) }
                }
            } else {
                MatchPages(count: history.matches.count, rowHeight: 380) { range in
                    List { matchRows(Array(history.matches[range])) }
                }
            }
        }.scrollContentBackground(.hidden)
    }

    private func matchRows(_ matches: [MatchRecord]) -> some View {
        ForEach(matches) { match in
            MatchHistoryRow(match: match) { export = Export(match: match, kind: $0) }
                .swipeActions {
                    Button("Obriši", systemImage: "trash", role: .destructive) {
                        history.delete(id: match.id)
                    }
                }
        }
    }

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
                            if isTablet {
                                tabletHistory
                            } else {
                                List {
                                    Section("UKUPNA STATISTIKA") {
                                        ForEach(history.careerStats) { stats in
                                            CareerStatsRow(stats: stats)
                                        }
                                    }

                                    Section("MEČEVI") {
                                        matchRows(history.matches)
                                    }
                                }
                                .listRowBackground(Color.white.opacity(0.045))
                                .scrollContentBackground(.hidden)
                            }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(AppBackground(library: true))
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
                    .font(.scoreNote)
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
                        .font(.scoreNote.bold()).foregroundStyle(.secondary)
                    if match.effectiveStatus == .completed {
                        Text("Pobednik: \(match.winnerName)").font(.scoreHeading)
                    } else {
                        Label("Prekinuta partija", systemImage: "pause.circle.fill")
                            .font(.scoreHeading).foregroundStyle(DartPalette.gold)
                    }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 6) {
                    Text(match.playedAt, format: .dateTime.day().month().hour().minute())
                        .font(.scoreNote).foregroundStyle(.secondary)
                    Button { export(.text) } label: {
                        Label("Podeli", systemImage: "square.and.arrow.up")
                            .labelStyle(.iconOnly)
                            .frame(minWidth: isTablet ? 44 : nil, minHeight: isTablet ? 44 : nil)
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
                    .frame(minWidth: isTablet ? 44 : nil, minHeight: isTablet ? 44 : nil)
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
                        Text(verbatim: "\(String(localized: "Prosek")) \(localizedDecimal(player.average)) · F9 \(localizedDecimal(player.firstNineAverage ?? 0)) · CO \(localizedPercentage(player.checkoutPercentage ?? 0))")
                            .font(.scoreDetail).foregroundStyle(.secondary)
                        Text("100+ \(player.tonPlus ?? 0) · 140+ \(player.tonFortyPlus ?? 0) · 180 \(player.maximums ?? 0) · CO max \(player.highestCheckout ?? 0)")
                            .font(.scoreDetail).foregroundStyle(.secondary)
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
    var cupDuel = false
    private var statisticsLink: some View {
        StatisticsLink(mode: cupDuel ? .duel : nil, rows: store.players.map { p in
            LiveRow(name: p.name, profile: p.profileID, metrics: [
                ("Preostalo", String(p.score)), ("AVG", ModeSummary.number(p.threeDartAverage)),
                ("Strelice", String(p.dartsThrown)), ("Legovi", String(p.legs)), ("Setovi", String(p.setCount)),
                ("Najbolja runda", String(p.bestVisit))])
        })
    }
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
                #if os(macOS)
                macGame(proxy.size)
                #else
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
                #endif
            }
        }
        #if !os(macOS)
        .toolbar {
            ToolbarItem(placement: .primaryAction) { statisticsLink }
            ToolbarItem(placement: .primaryAction) { HubButton(game: store, iconOnly: true) }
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
        #endif
        .confirmationDialog("Završiti trenutnu partiju?", isPresented: $showExitConfirmation) {
            Button("Završi i sačuvaj kao prekinutu", role: .destructive) {
                store.abandonMatch()
                close()
            }
            Button("Otkaži", role: .cancel) {}
        }
        .gameResult(Text(resultTitle), isPresented: winnerPresented, message: Text(matchSummary)) {
            GameResultPanel(category: Text("X01"), headline: Text(resultTitle),
                            players: store.players, winner: store.winnerIndex,
                            primary: store.isMatchOver ? "Revanš" : "Sledeći leg",
                            proceed: continueGame, close: close, isFinal: store.isMatchOver)
        } actions: {
            if store.isMatchOver {
                Button("Revanš", action: continueGame)
            } else {
                Button("Sledeći leg", action: continueGame)
            }
            Button("Nova partija", action: close)
        }
        .onAppear {
            IdleTimerManager.shared.settingsChanged(enabled: UsabilitySettingsStore.shared.preferences.keepScreenAwake)
            IdleTimerManager.shared.setGameActive(true)
        }
        .onDisappear { IdleTimerManager.shared.setGameActive(false) }
    }

    private func continueGame() {
        if store.isMatchOver { store.rematch() } else { store.nextLeg() }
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

    @Environment(\.dynamicTypeSize) private var type

    private func tabletGame(_ size: CGSize) -> some View {
        let horizontal = size.width >= 820 && size.width > size.height && !type.isAccessibilitySize
        let margin: CGFloat = size.width < 600 || (isTablet && size.height < 720) ? 10 : 20
        let extra: CGFloat = store.checkoutHint == nil ? 0 : (checkoutDisplay == .text ? 90 : 260)
        let reservedHeight: CGFloat = horizontal ? (inputMode == .darts ? 245 : 360)
            : (store.players.count > 2 ? 720 : 660) + extra + (inputMode == .darts ? 0 : 120)
        let keyHeight = min(horizontal ? 120 : 108, max(44, (size.height - reservedHeight) / 5))
        return Group {
            if scoreboardOnly {
                ScrollView {
                    tabletScores(columns: size.width >= 650 ? 2 : 1, size: size)
                        .frame(minHeight: max(0, size.height - 2 * margin))
                }
            } else if isTablet && (size.width < 600 || size.height < 510 || (!horizontal && size.height < 820) || type.isAccessibilitySize) {
                ScrollView {
                    VStack(spacing: 12) {
                        Button { scoreboardOnly = true } label: {
                            VStack(spacing: 8) {
                                HStack {
                                    Text(store.activePlayer.name).font(.scoreHeading)
                                    Spacer()
                                    Text(verbatim: "\(store.activePlayer.score)").sportsScore()
                                    Image(systemName: "rectangle.split.2x1")
                                }
                                HStack {
                                    ForEach(0..<3, id: \.self) { tabletVisitSlot($0) }
                                    Text(verbatim: "Σ \(store.turnTotal)").font(.headline)
                                }
                                if let message = store.message { Text(message).foregroundStyle(tabletRed) }

                            }.padding(12).sportsSurface()
                        }.buttonStyle(.plain).accessibilityHint("Semafor")
                        if let hint = store.checkoutHint {
                            checkoutDisplayPicker
                            if checkoutDisplay == .text {
                                Text(hint).font(.title2.bold())
                            } else {
                                CheckoutDartboardView(hint: hint).frame(height: 210)
                            }
                        }
                        inputPanel(compact: true)
                            .frame(height: inputMode == .board ? max(420, size.width + 110) : nil)
                    }
                }
            } else if horizontal {
                HStack(alignment: .top, spacing: 20) {
                    ScrollView {
                        tabletScores(columns: 1, size: size)
                    }
                    .frame(width: min(620, size.width * 0.44))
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
        let large = scoreboardOnly || (store.players.count <= 2 && (rows == 1 || (size.height >= 550 && store.checkoutHint == nil)))
        let available = max(60, (size.height - (store.checkoutHint == nil ? 312 : 438)) / CGFloat(max(rows, 1)) - 94)
        let compactSize: CGFloat = count == 2 ? min(88, size.width * 0.09) : min(100, max(54, (size.height - 335) / CGFloat(max(rows, 1)) * 0.65))
        let displaySize = isTablet ? min(available, 260, size.width / CGFloat(count) * 0.36)
            : min(180, size.width / CGFloat(count) * 0.32)
        let scoreSize: CGFloat = scoreboardOnly ? displaySize
            : large ? min(134, size.width * 0.128, size.height * (rows == 2 ? 0.104 : 0.125)) : compactSize
        return VStack(spacing: 12) {
            HStack {
                Label(store.gameType.title, systemImage: "scope")
                Spacer()
                Text(store.doubleOut ? "DOUBLE OUT" : "STRAIGHT OUT")
            }
            .font(isTablet ? .scoreHeading.monospacedDigit() : .headline)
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
            #if os(macOS)
            .font(.system(size: scoreboardOnly ? 32 : 25, weight: .bold, design: .rounded))
            #else
            .font(.system(scoreboardOnly ? .largeTitle : .title2, design: .rounded, weight: .bold))
            #endif
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(recorded || current ? accent.opacity(0.24) : Color.primary.opacity(0.07), in: shape)
            .overlay(shape.strokeBorder(recorded || current ? accent : .clear, lineWidth: current ? 2.5 : 1.5))
            .accessibilityLabel(Text("Strelica \(index + 1) od 3"))
            .accessibilityValue(Text(verbatim: recorded ? store.darts[index].label : "—"))
            .accessibilityAddTraits(current ? .isSelected : [])
    }

    private var tabletRed: Color { scheme == .light ? DartPalette.darkRed : .pink }

    private func tabletPlayer(_ player: Player, active: Bool, scoreSize: CGFloat, large: Bool) -> some View {
        let layout = large || type.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if player.botDifficulty != nil { Image(systemName: "cpu") }
                    Text(player.name).font(.title3.bold()).lineLimit(type.isAccessibilitySize ? nil : 2)
                    Spacer(minLength: 0)
                    if active {
                        Label("Na potezu", systemImage: "arrowtriangle.right.fill")
                            .font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7)
                            .foregroundStyle(.white).padding(7)
                            .background(isTablet ? Color.black.opacity(0.45) : DartPalette.darkRed, in: Capsule())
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
        .foregroundStyle(isTablet && active ? Color.white : Color.primary)
        .padding(large ? 16 : 10)
        .background(active ? (isTablet ? DartPalette.darkRed : DartPalette.red.opacity(0.12)) : Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 20))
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
            if isTablet && !type.isAccessibilitySize {
                ModeSegments(labels: InputMode.allCases.map(\.title), choice: Binding(
                    get: { InputMode.allCases.firstIndex(of: inputMode) ?? 0 },
                    set: { inputMode = InputMode.allCases[$0] }), height: 48)
            } else {
                Picker("Način unosa", selection: $inputMode) {
                    ForEach(InputMode.allCases) { Text($0.title).tag($0) }
                }
                .matchPicker()
            }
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
            #if os(macOS)
            macSegments(DartMultiplier.allCases, selection: $store.selectedMultiplier) { $0.title }
            #else
            if isTablet && !type.isAccessibilitySize {
                ModeSegments(labels: DartMultiplier.allCases.map(\.title), choice: Binding(
                    get: { store.selectedMultiplier.rawValue },
                    set: { store.selectedMultiplier = DartMultiplier(rawValue: $0) ?? .single }
                ), offset: 1, height: 44)
            } else {
                Picker("Množilac", selection: $store.selectedMultiplier) {
                    ForEach(DartMultiplier.allCases) { Text($0.title).tag($0) }
                }
                .matchPicker()
            }
            #endif

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: isTablet && type.isAccessibilitySize ? 3 : 5), spacing: 8) {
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

#if os(macOS)
// A repeated throw keeps the same color, but each step has its own number.
private enum MacCheckout {
    static func color(_ target: CheckoutTarget, in route: [CheckoutTarget]) -> Color {
        switch route.firstIndex(of: target) {
        case 0: .yellow
        case 1: .cyan
        default: Color(red: 1, green: 0.5, blue: 0.75)
        }
    }
}

private struct MacCheckoutRoute: View {
    let hint: String
    let large: Bool
    let compact: Bool

    var body: some View {
        let route = CheckoutTarget.route(from: hint)
        HStack(spacing: 6) {
            ForEach(Array(route.enumerated()), id: \.offset) { index, target in
                HStack(spacing: compact ? 2 : 5) {
                    Text(verbatim: String(index + 1))
                        .font(.system(size: large ? 19 : 14, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(4).background(.black, in: Circle())
                    Text(verbatim: target.label)
                        .font(.system(size: large ? 36 : (compact ? 18 : 24), weight: .heavy, design: .rounded))
                        .foregroundStyle(.black)
                }
                .padding(.horizontal, compact ? 4 : 9).padding(.vertical, 5)
                .background(MacCheckout.color(target, in: route), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .lineLimit(1).minimumScaleFactor(0.55)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Checkout meta: \(hint)")
    }
}

private struct MacCheckoutBoard: View {
    let hint: String

    var body: some View {
        let route = CheckoutTarget.route(from: hint)
        ZStack {
            Image("DartBoard")
                .resizable().scaledToFit().grayscale(1)
                .overlay(Color.black.opacity(0.44))
            ForEach(Array(route.enumerated()), id: \.offset) { index, target in
                if route.firstIndex(of: target) == index {
                    CheckoutMask(targets: [target])
                        .fill(MacCheckout.color(target, in: route))
                        .stroke(.black, lineWidth: 1)
                }
            }
        }
        .clipShape(Circle())
        .accessibilityHidden(true)
    }
}

private extension GameView {
    func macGame(_ bounds: CGSize) -> some View {
        let width = max(0, bounds.width - 36)
        let height = max(0, bounds.height - 92)
        let stacked = !scoreboardOnly && height > width
        let scoreWidth = scoreboardOnly || stacked ? width : min(width * 0.49, 760)
        let scoreHeight = stacked ? height * 0.44 : height
        let inputHeight = stacked ? height - scoreHeight - 18 : height
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 18)) : AnyLayout(HStackLayout(spacing: 18))
        return VStack(spacing: 12) {
            HStack(spacing: 16) {
                ScreenBack {
                    if scoreboardOnly { scoreboardOnly = false } else { pause() }
                }
                Spacer()
                Label(store.gameType.title, systemImage: "scope")
                    .font(.system(size: 23, weight: .heavy, design: .rounded))
                Text(store.doubleOut ? "DOUBLE OUT" : "STRAIGHT OUT").font(.system(size: 16, weight: .bold))
                Spacer()
                statisticsLink
                HubButton(game: store, iconOnly: true)
                if !scoreboardOnly {
                    Button("Semafor", systemImage: "rectangle.split.2x1") { scoreboardOnly = true }
                    Button("Završi", systemImage: "stop.circle") { showExitConfirmation = true }
                }
                Button("Undo", systemImage: "arrow.uturn.backward") { store.undo() }
                    .disabled(!store.canUndo || store.isBotTurn)
            }
            .labelStyle(.titleAndIcon).font(.system(size: 17, weight: .semibold))
            .buttonStyle(.bordered).controlSize(.extraLarge).frame(height: 44)

            layout {
                macScores(width: scoreWidth, height: scoreHeight, stacked: stacked)
                    .frame(width: scoreWidth, height: scoreHeight)
                if !scoreboardOnly {
                    macEntry(height: inputHeight)
                        .frame(maxWidth: .infinity).frame(height: inputHeight)
                }
            }
        }
        .padding(18)
    }

    func macScores(width: CGFloat, height: CGFloat, stacked: Bool) -> some View {
        let players = store.players
        let columns = (scoreboardOnly || stacked) && players.count > 1 ? 2 : 1
        let rows = max(1, (players.count + columns - 1) / columns)
        let gap: CGFloat = 10
        let hint = store.checkoutHint
        let minimum: CGFloat = scoreboardOnly ? 112 : 98
        let available = height - CGFloat(rows) * (gap + 62)
        let boardSize = min(width * 0.48, height * (scoreboardOnly ? 0.49 : 0.44), available, 420)
        let visitHeight = hint == nil ? minimum : max(138, boardSize)
        let cardHeight = max(58, (height - visitHeight) / CGFloat(rows) - gap)
        let cardWidth = (width - gap * CGFloat(columns - 1)) / CGFloat(columns)
        return VStack(spacing: gap) {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: gap), count: columns), spacing: gap) {
                ForEach(Array(players.enumerated()), id: \.element.id) { index, player in
                    macPlayer(player, active: index == store.activePlayerIndex, width: cardWidth, height: cardHeight)
                }
            }
            HStack(spacing: 8) {
                VStack(spacing: 8) {
                    Group {
                        if let message = store.message {
                            Text(message).foregroundStyle(tabletRed)
                        } else {
                            Text("Rezultat runde: \(store.turnTotal)")
                        }
                    }
                    .font(.system(size: scoreboardOnly ? 24 : 19, weight: .bold))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    HStack(spacing: 10) {
                        ForEach(0..<3, id: \.self) { tabletVisitSlot($0) }
                    }
                    if let hint {
                        MacCheckoutRoute(hint: hint, large: scoreboardOnly, compact: width - visitHeight < 280)
                    }
                }
                .padding(.horizontal, 10)
                if let hint {
                    MacCheckoutBoard(hint: hint)
                        .frame(width: visitHeight - 8, height: visitHeight - 8)
                        .padding(.trailing, 4)
                }
            }
            .frame(height: visitHeight)
            .sportsSurface(radius: 18)
        }
    }

    func macPlayer(_ player: Player, active: Bool, width: CGFloat, height: CGFloat) -> some View {
        let tall = height >= 164
        let inset: CGFloat = tall ? 16 : 10
        let nameSize = min(40, max(18, height * (tall ? 0.14 : 0.22)))
        let fontSize = tall ? min(width * 0.43, (height - nameSize - 54) * 0.86)
                            : min(width * 0.22, height * 0.74)
        let layout = tall ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 7) {
                    if active {
                        Image(systemName: "arrowtriangle.right.fill").foregroundStyle(DartPalette.red)
                            .accessibilityLabel("Na potezu")
                    }
                    if player.botDifficulty != nil { Image(systemName: "cpu") }
                    Text(player.name).font(.system(size: nameSize, weight: .bold, design: .rounded))
                        .lineLimit(1).minimumScaleFactor(0.65)
                    Spacer(minLength: 0)
                    if active && tall {
                        Text("NA POTEZU").font(.system(size: 14, weight: .heavy))
                            .foregroundStyle(.white).padding(.horizontal, 10).padding(.vertical, 5)
                            .background(Color.black.opacity(0.45), in: Capsule())
                    }
                }
                Text(verbatim: "SET \(player.setCount)   LEG \(player.legs)   AVG \(localizedDecimal(player.threeDartAverage))   F9 \(localizedDecimal(player.firstNineAverage))   CO \(localizedPercentage(player.checkoutPercentage))")
                    .font(.system(size: tall ? 17 : 14, weight: .semibold, design: .rounded))
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
            }
            Text(verbatim: "\(player.score)")
                .font(.system(size: max(32, fontSize), weight: .black, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.55)
                .contentTransition(.numericText()).layoutPriority(1)
                .frame(maxWidth: tall ? .infinity : nil, maxHeight: .infinity)
        }
        .padding(.horizontal, inset).padding(.vertical, tall ? 10 : 5)
        .frame(width: width, height: height)
        .background(active ? DartPalette.red.opacity(0.13) : Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 20))
        .sportsSurface(radius: 20)
        .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(active ? DartPalette.red : .primary.opacity(0.15), lineWidth: active ? 4 : 1))
        .accessibilityElement(children: .combine)
    }

    func macEntry(height: CGFloat) -> some View {
        let key = inputMode == .darts ? (height - 190) / 5 : (height - 350) / 4
        return VStack(spacing: 12) {
            macSegments(InputMode.allCases, selection: $inputMode) { $0.title }
            if inputMode == .board {
                DartboardInputView(store: store, fitsPanel: true)
            } else {
                ScrollView {
                    Group {
                        switch inputMode {
                        case .darts: dartInput
                        case .visit: quickVisitInput
                        case .remaining: remainingInput
                        case .board: EmptyView()
                        }
                    }
                    .environment(\.tabletKeyHeight, min(124, max(44, key)))
                }
                .scrollBounceBehavior(.basedOnSize)
            }
        }
        .padding(14)
        .sportsSurface(radius: 22)
        .disabled(store.isTransitioning || store.isBotTurn)
    }


}
#endif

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
        guard usesFullScreens, scheme == .light else { return accent }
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
                #if os(macOS)
                .font(.system(size: min(44, max(23, keyHeight * 0.42)), weight: .heavy, design: .rounded)).lineLimit(1).minimumScaleFactor(0.65)
                #else
                .font(.system(usesFullScreens ? .title : .title3, design: .rounded, weight: .bold))
                .minimumScaleFactor(isTablet ? 0.72 : 1)
                #endif
                .foregroundStyle(keyColor)
                .frame(maxWidth: .infinity, minHeight: keyHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background((usesFullScreens ? keyColor : accent).opacity(accent == DartPalette.offWhite ? 0.07 : 0.15), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke((usesFullScreens ? keyColor : accent).opacity(usesFullScreens ? 0.18 : 0.3), lineWidth: 1))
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
            TextField("Igrač \(number)", text: $text, prompt: usesFullScreens ? Text("Igrač \(number)").foregroundColor(.secondary) : nil)
                .textFieldStyle(.plain)
                .font(.scoreHeading)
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
        .background(usesFullScreens && scheme == .light ? Color.white.opacity(0.9) : .black.opacity(0.2), in: RoundedRectangle(cornerRadius: 12))
    }
}

private struct SectionTitle: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }
    var body: some View { Text(text).font(.scoreNote.bold()).foregroundStyle(.secondary) }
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
