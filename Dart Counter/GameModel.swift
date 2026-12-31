import SwiftUI
import Combine

enum GameType: Int, CaseIterable, Identifiable, Codable {
    case threeOhOne = 301
    case fiveOhOne = 501
    case sevenOhOne = 701

    var id: Int { rawValue }
    var title: String { "\(rawValue)" }
}

enum BotDifficulty: String, CaseIterable, Identifiable, Codable {
    case beginner, advanced, professional

    var id: Self { self }
    var title: String {
        switch self {
        case .beginner: String(localized: "Početnik")
        case .advanced: String(localized: "Napredni")
        case .professional: String(localized: "Profesionalac")
        }
    }
    var botName: String {
        switch self {
        case .beginner: String(localized: "Bot Početnik")
        case .advanced: String(localized: "Bot Napredni")
        case .professional: String(localized: "Bot Profesionalac")
        }
    }
    fileprivate var accuracy: Double {
        switch self { case .beginner: 0.12; case .advanced: 0.30; case .professional: 0.48 }
    }
}

struct Player: Identifiable, Equatable, Codable {
    var id = UUID()
    var profileID: UUID?
    var name: String
    var botDifficulty: BotDifficulty? = nil
    var score: Int
    var legs: Int = 0
    var totalScored: Int = 0
    var dartsThrown: Int = 0
    var bestVisit: Int = 0
    var sets: Int?
    var firstNineScored: Int?
    var firstNineDarts: Int?
    var checkoutAttempts: Int?
    var checkoutHits: Int?
    var tonPlus: Int?
    var tonFortyPlus: Int?
    var maximums: Int?
    var highestCheckout: Int?
    var analytics: MatchAnalytics?

    var threeDartAverage: Double {
        guard dartsThrown > 0 else { return 0 }
        return Double(totalScored) / Double(dartsThrown) * 3
    }
    var setCount: Int { sets ?? 0 }
    var firstNineAverage: Double {
        guard (firstNineDarts ?? 0) > 0 else { return 0 }
        return Double(firstNineScored ?? 0) / Double(firstNineDarts ?? 1) * 3
    }
    var checkoutPercentage: Double {
        guard (checkoutAttempts ?? 0) > 0 else { return 0 }
        return Double(checkoutHits ?? 0) / Double(checkoutAttempts ?? 1) * 100
    }
}

enum DartMultiplier: Int, CaseIterable, Identifiable, Codable {
    case single = 1
    case double = 2
    case triple = 3

    var id: Int { rawValue }
    var shortName: String {
        switch self {
        case .single: "S"
        case .double: "D"
        case .triple: "T"
        }
    }

    var title: String {
        switch self {
        case .single: String(localized: "Single")
        case .double: String(localized: "Double")
        case .triple: String(localized: "Triple")
        }
    }
}

struct DartThrow: Identifiable, Equatable, Codable {
    var id = UUID()
    let segment: Int
    let multiplier: DartMultiplier

    var value: Int { segment * multiplier.rawValue }
    var label: String {
        if segment == 0 { return String(localized: "Promašaj") }
        if segment == 25 { return multiplier == .double ? "Bull" : "25" }
        return "\(multiplier.shortName)\(segment)"
    }
}

struct TurnSnapshot {
    let players: [Player]
    let activePlayerIndex: Int
    let darts: [DartThrow]
    let selectedMultiplier: DartMultiplier
    let turnStartScore: Int
    let message: String?
    let winnerIndex: Int?
}

@MainActor
final class GameStore: ObservableObject {
    @Published var players: [Player]
    @Published var activePlayerIndex = 0
    @Published var darts: [DartThrow] = []
    @Published var selectedMultiplier: DartMultiplier = .single
    @Published var message: String?
    @Published var winnerIndex: Int?
    @Published private(set) var isTransitioning = false

    let gameType: GameType
    let doubleOut: Bool
    let legsToWin: Int
    let setsToWin: Int
    private(set) var legStarterIndex: Int
    private var turnStartScore: Int
    private var history: [TurnSnapshot] = []
    // Cup duels must never overwrite the regular match or its Watch snapshot.
    private let cupMatchID: UUID?
    private var transitionTask: Task<Void, Never>?

    init(gameType: GameType, playerNames: [String], doubleOut: Bool, legsToWin: Int, setsToWin: Int, startingPlayerIndex: Int, botDifficulty: BotDifficulty? = nil, cupMatchID: UUID? = nil) {
        self.cupMatchID = cupMatchID
        self.gameType = gameType
        self.doubleOut = doubleOut
        self.legsToWin = legsToWin
        self.setsToWin = setsToWin
        self.players = playerNames.enumerated().map { index, name in
            Player(
                profileID: PlayerProfileStore.shared.profiles.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })?.id,
                name: name,
                botDifficulty: index == 1 ? botDifficulty : nil,
                score: gameType.rawValue,
                analytics: MatchAnalytics()
            )
        }
        self.legStarterIndex = min(max(0, startingPlayerIndex), max(0, playerNames.count - 1))
        self.activePlayerIndex = self.legStarterIndex
        self.turnStartScore = gameType.rawValue
        persist()
        scheduleBotTurnIfNeeded()
    }

    convenience init?(saved: SavedGame) {
        self.init(saved: saved, cupMatchID: nil)
    }

    init?(saved: SavedGame, cupMatchID: UUID?) {
        self.cupMatchID = cupMatchID
        guard !saved.players.isEmpty, saved.players.indices.contains(saved.activePlayerIndex) else { return nil }
        gameType = saved.gameType
        doubleOut = saved.doubleOut
        legsToWin = saved.legsToWin
        setsToWin = saved.setsToWin ?? 1
        players = saved.players
        legStarterIndex = saved.legStarterIndex ?? saved.activePlayerIndex
        activePlayerIndex = saved.activePlayerIndex
        darts = saved.darts
        turnStartScore = saved.turnStartScore
        selectedMultiplier = saved.selectedMultiplier
        message = saved.message
        winnerIndex = saved.winnerIndex

        // A turn transition may have been pending when the app was closed.
        if winnerIndex == nil && (darts.count >= 3 || message != nil) {
            activePlayerIndex = (activePlayerIndex + 1) % players.count
            turnStartScore = players[activePlayerIndex].score
            darts = []
            selectedMultiplier = .single
            message = nil
        }
        persist()
        scheduleBotTurnIfNeeded()
    }

    var activePlayer: Player { players[activePlayerIndex] }
    var isBotTurn: Bool { activePlayer.botDifficulty != nil && winnerIndex == nil }
    var turnTotal: Int { darts.reduce(0) { $0 + $1.value } }
    var canUndo: Bool { !history.isEmpty }
    var checkoutHint: String? {
        CheckoutTable.suggestion(for: activePlayer.score, doubleOut: doubleOut, maxDarts: max(0, 3 - darts.count))
    }
    var isMatchOver: Bool {
        guard let winnerIndex else { return false }
        return players[winnerIndex].setCount >= setsToWin
    }

    func throwDart(segment: Int) {
        guard winnerIndex == nil, !isTransitioning, darts.count < 3 else { return }
        defer { persist() }

        let multiplier: DartMultiplier
        if segment == 0 || segment == 25 {
            multiplier = segment == 25 && selectedMultiplier == .double ? .double : .single
        } else {
            multiplier = selectedMultiplier
        }

        saveSnapshot()
        let dart = DartThrow(segment: segment, multiplier: multiplier)
        if doubleOut && activePlayer.score <= 50 && multiplier == .double {
            players[activePlayerIndex].checkoutAttempts = (players[activePlayerIndex].checkoutAttempts ?? 0) + 1
        }
        darts.append(dart)
        FeedbackManager.shared.play(.tap)
        let remaining = turnStartScore - turnTotal

        if remaining < 0 || (doubleOut && remaining == 1) {
            players[activePlayerIndex].score = turnStartScore
            recordVisit(scored: 0)
            message = String(localized: "Bust")
            FeedbackManager.shared.play(.warning)
            finishTurn(after: 0.65)
            return
        }

        if remaining == 0 {
            if !doubleOut || dart.multiplier == .double {
                players[activePlayerIndex].score = 0
                recordVisit(scored: turnStartScore)
                players[activePlayerIndex].checkoutHits = (players[activePlayerIndex].checkoutHits ?? 0) + 1
                players[activePlayerIndex].highestCheckout = max(players[activePlayerIndex].highestCheckout ?? 0, turnStartScore)
                completeLeg()
            } else {
                players[activePlayerIndex].score = turnStartScore
                recordVisit(scored: 0)
                message = String(localized: "Bust — potreban je double")
                FeedbackManager.shared.play(.warning)
                finishTurn(after: 0.65)
            }
            return
        }

        players[activePlayerIndex].score = remaining
        message = nil
        if darts.count == 3 {
            recordVisit(scored: turnStartScore - remaining)
            finishTurn(after: 0.25)
        }
    }

    func undo() {
        // Bot turns create their own snapshots while playing automatically. When
        // the bot has finished, those snapshots sit above the user's last
        // action, so Undo must skip them instead of replaying the bot turn.
        while let snapshot = history.last,
              snapshot.players.indices.contains(snapshot.activePlayerIndex),
              snapshot.players[snapshot.activePlayerIndex].botDifficulty != nil {
            history.removeLast()
        }
        guard let snapshot = history.popLast() else { return }
        transitionTask?.cancel()
        isTransitioning = false
        players = snapshot.players
        activePlayerIndex = snapshot.activePlayerIndex
        darts = snapshot.darts
        selectedMultiplier = snapshot.selectedMultiplier
        turnStartScore = snapshot.turnStartScore
        message = snapshot.message
        winnerIndex = snapshot.winnerIndex
        FeedbackManager.shared.play(.selection)
        persist()
        scheduleBotTurnIfNeeded()
    }

    func nextLeg() {
        transitionTask?.cancel()
        isTransitioning = false
        if let winnerIndex, players[winnerIndex].legs >= legsToWin {
            for index in players.indices { players[index].legs = 0 }
        }
        let nextStarter = (legStarterIndex + 1) % players.count
        legStarterIndex = nextStarter
        for index in players.indices {
            players[index].score = gameType.rawValue
            players[index].analytics?.currentLegDarts = 0
        }
        activePlayerIndex = nextStarter
        turnStartScore = gameType.rawValue
        darts = []
        history = []
        winnerIndex = nil
        message = nil
        selectedMultiplier = .single
        persist()
        scheduleBotTurnIfNeeded()
    }

    func rematch() {
        transitionTask?.cancel()
        isTransitioning = false
        legStarterIndex = (legStarterIndex + 1) % players.count
        for index in players.indices {
            players[index].score = gameType.rawValue
            players[index].legs = 0
            players[index].sets = 0
            players[index].totalScored = 0
            players[index].dartsThrown = 0
            players[index].bestVisit = 0
            players[index].firstNineScored = 0
            players[index].firstNineDarts = 0
            players[index].checkoutAttempts = 0
            players[index].checkoutHits = 0
            players[index].tonPlus = 0
            players[index].tonFortyPlus = 0
            players[index].maximums = 0
            players[index].highestCheckout = 0
            players[index].analytics = MatchAnalytics()
        }
        activePlayerIndex = legStarterIndex
        turnStartScore = gameType.rawValue
        darts = []
        history = []
        winnerIndex = nil
        message = nil
        selectedMultiplier = .single
        persist()
        scheduleBotTurnIfNeeded()
    }

    func abandonMatch() {
        MiniHub.shared.display(self, state: "abandoned")
        transitionTask?.cancel()
        MatchHistoryStore.shared.addAbandoned(game: self)
        clearSnapshot()
    }

    private func saveSnapshot() {
        history.append(TurnSnapshot(
            players: players,
            activePlayerIndex: activePlayerIndex,
            darts: darts,
            selectedMultiplier: selectedMultiplier,
            turnStartScore: turnStartScore,
            message: message,
            winnerIndex: winnerIndex
        ))
    }

    private func finishTurn(after delay: Double) {
        transitionTask?.cancel()
        isTransitioning = true
        transitionTask = Task {
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            guard winnerIndex == nil else { return }
            activePlayerIndex = (activePlayerIndex + 1) % players.count
            turnStartScore = players[activePlayerIndex].score
            darts = []
            selectedMultiplier = .single
            message = nil
            isTransitioning = false
            persist()
            scheduleBotTurnIfNeeded()
        }
    }

    private func scheduleBotTurnIfNeeded() {
        guard winnerIndex == nil, !isTransitioning, activePlayer.botDifficulty != nil else { return }
        transitionTask?.cancel()
        transitionTask = Task {
            try? await Task.sleep(for: .milliseconds(650))
            guard !Task.isCancelled, winnerIndex == nil, let difficulty = activePlayer.botDifficulty else { return }
            for _ in 0..<3 {
                guard !Task.isCancelled, winnerIndex == nil, activePlayer.botDifficulty != nil, !isTransitioning else { break }
                let target = botTarget(for: activePlayer.score - turnTotal)
                let hit = botHit(aimingAt: target, difficulty: difficulty)
                selectedMultiplier = hit.multiplier
                throwDart(segment: hit.segment)
                try? await Task.sleep(for: .milliseconds(520))
            }
        }
    }

    private func botTarget(for remaining: Int) -> DartThrow {
        if let hint = CheckoutTable.suggestion(for: remaining, doubleOut: doubleOut, maxDarts: 3),
           let first = hint.components(separatedBy: "·").first?.trimmingCharacters(in: .whitespaces),
           let dart = parseBotDart(first) { return dart }
        if remaining <= 40, remaining.isMultiple(of: 2), doubleOut { return DartThrow(segment: remaining / 2, multiplier: .double) }
        if remaining < 60 { return DartThrow(segment: min(20, max(1, remaining)), multiplier: .single) }
        return DartThrow(segment: 20, multiplier: .triple)
    }

    private func parseBotDart(_ label: String) -> DartThrow? {
        if label == "Bull" { return DartThrow(segment: 25, multiplier: .double) }
        if label == "25" { return DartThrow(segment: 25, multiplier: .single) }
        guard let prefix = label.first, let segment = Int(label.dropFirst()) else { return nil }
        let multiplier: DartMultiplier = prefix == "D" ? .double : (prefix == "T" ? .triple : .single)
        return DartThrow(segment: segment, multiplier: multiplier)
    }

    private func botHit(aimingAt target: DartThrow, difficulty: BotDifficulty) -> DartThrow {
        if Double.random(in: 0...1) < difficulty.accuracy { return target }
        if Double.random(in: 0...1) < 0.08 { return DartThrow(segment: 0, multiplier: .single) }
        if target.segment == 25 { return DartThrow(segment: Int.random(in: 1...20), multiplier: .single) }
        let neighbors = [20:[1,5], 1:[18,20], 18:[4,1], 4:[13,18], 13:[6,4], 6:[10,13], 10:[15,6], 15:[2,10], 2:[17,15], 17:[3,2], 3:[19,17], 19:[7,3], 7:[16,19], 16:[8,7], 8:[11,16], 11:[14,8], 14:[9,11], 9:[12,14], 12:[5,9], 5:[20,12]]
        let segment = neighbors[target.segment]?.randomElement() ?? target.segment
        let multiplier: DartMultiplier = Double.random(in: 0...1) < 0.65 ? .single : target.multiplier
        return DartThrow(segment: segment, multiplier: multiplier)
    }

    func enterVisit(total: Int, dartsUsed: Int, finishedOnDouble: Bool) -> String? {
        guard winnerIndex == nil, !isTransitioning, darts.isEmpty else { return String(localized: "Sačekaj sledeću rundu.") }
        guard (0...180).contains(total) else { return String(localized: "Runda mora biti između 0 i 180.") }
        guard (1...3).contains(dartsUsed) else { return String(localized: "Izaberi broj strelica.") }
        guard DartScoring.isReachable(total: total, darts: dartsUsed) else {
            return String(localized: "\(total) nije moguć sa \(dartsUsed) strelice.")
        }

        let remaining = turnStartScore - total
        if remaining == 0 && doubleOut && !finishedOnDouble {
            return String(localized: "Potvrdi da je poslednja strelica bila double.")
        }

        saveSnapshot()
        defer { persist() }

        if remaining < 0 || (doubleOut && remaining == 1) {
            players[activePlayerIndex].score = turnStartScore
            recordVisit(scored: 0, dartsUsed: dartsUsed)
            message = String(localized: "Bust")
            FeedbackManager.shared.play(.warning)
            finishTurn(after: 0.65)
            return nil
        }

        if remaining == 0 {
            players[activePlayerIndex].score = 0
            recordVisit(scored: total, dartsUsed: dartsUsed)
            if finishedOnDouble {
                players[activePlayerIndex].checkoutAttempts = (players[activePlayerIndex].checkoutAttempts ?? 0) + 1
                players[activePlayerIndex].checkoutHits = (players[activePlayerIndex].checkoutHits ?? 0) + 1
            }
            players[activePlayerIndex].highestCheckout = max(players[activePlayerIndex].highestCheckout ?? 0, total)
            completeLeg()
            return nil
        }

        players[activePlayerIndex].score = remaining
        recordVisit(scored: total, dartsUsed: dartsUsed)
        message = String(localized: "Runda \(total)")
        finishTurn(after: 0.25)
        return nil
    }

    func enterRemaining(_ remaining: Int, dartsUsed: Int, finishedOnDouble: Bool) -> String? {
        guard remaining >= 0 else { return String(localized: "Preostali rezultat ne može biti negativan.") }
        guard remaining <= activePlayer.score else { return String(localized: "Preostali rezultat mora biti manji od trenutnog.") }
        let total = activePlayer.score - remaining
        guard total <= 180 else { return String(localized: "Jednom rundom može se skinuti najviše 180.") }
        return enterVisit(total: total, dartsUsed: dartsUsed, finishedOnDouble: finishedOnDouble)
    }

    private func recordVisit(scored: Int, dartsUsed: Int? = nil) {
        let used = dartsUsed ?? darts.count
        players[activePlayerIndex].analytics?.recordVisit(
            points: scored, used: used, startingAt: turnStartScore,
            doubleOut: doubleOut, darts: dartsUsed == nil ? darts : []
        )
        let previousDarts = players[activePlayerIndex].dartsThrown
        players[activePlayerIndex].totalScored += scored
        players[activePlayerIndex].dartsThrown += used
        players[activePlayerIndex].bestVisit = max(players[activePlayerIndex].bestVisit, scored)
        if previousDarts < 9 {
            let counted = min(used, 9 - previousDarts)
            if counted == used {
                players[activePlayerIndex].firstNineScored = (players[activePlayerIndex].firstNineScored ?? 0) + scored
                players[activePlayerIndex].firstNineDarts = (players[activePlayerIndex].firstNineDarts ?? 0) + counted
            }
        }
        if scored == 180 { players[activePlayerIndex].maximums = (players[activePlayerIndex].maximums ?? 0) + 1 }
        else if scored >= 140 { players[activePlayerIndex].tonFortyPlus = (players[activePlayerIndex].tonFortyPlus ?? 0) + 1 }
        else if scored >= 100 { players[activePlayerIndex].tonPlus = (players[activePlayerIndex].tonPlus ?? 0) + 1 }
    }

    private func completeLeg() {
        players[activePlayerIndex].analytics?.finishLeg()
        players[activePlayerIndex].legs += 1
        if players[activePlayerIndex].legs >= legsToWin {
            players[activePlayerIndex].sets = players[activePlayerIndex].setCount + 1
        }
        winnerIndex = activePlayerIndex
        FeedbackManager.shared.play(.success)
        if isMatchOver { message = String(localized: "Meč za \(activePlayer.name)!"); MatchHistoryStore.shared.add(game: self) }
        else if players[activePlayerIndex].legs >= legsToWin { message = String(localized: "Set za \(activePlayer.name)!") }
        else { message = String(localized: "Leg za \(activePlayer.name)!") }
    }

    private func clearSnapshot() {
        if let cupMatchID { CupSnapshot.remove(cupMatchID) }
        else { ActiveGameStore.clear() }
    }

    func pauseForNavigation() {
        transitionTask?.cancel()
        if isTransitioning {
            activePlayerIndex = (activePlayerIndex + 1) % players.count
            turnStartScore = players[activePlayerIndex].score
            darts = []
            selectedMultiplier = .single
            message = nil
            isTransitioning = false
        }
        persist()
        MiniHub.shared.display(self, state: "paused")
    }

    func resumeAfterNavigation() {
        MiniHub.shared.display(self)
        scheduleBotTurnIfNeeded()
    }

    private func persist() {
        MiniHub.shared.display(self)
        if isMatchOver {
            clearSnapshot()
            return
        }
        let snapshot = SavedGame(
            gameType: gameType,
            doubleOut: doubleOut,
            legsToWin: legsToWin,
            setsToWin: setsToWin,
            players: players,
            activePlayerIndex: activePlayerIndex,
            darts: darts,
            turnStartScore: turnStartScore,
            selectedMultiplier: selectedMultiplier,
            message: message,
            winnerIndex: winnerIndex,
            legStarterIndex: legStarterIndex
        )
        if let cupMatchID { CupSnapshot.save(snapshot, for: cupMatchID) }
        else { ActiveGameStore.save(snapshot) }
    }
}

enum DartScoring {
    private static let oneDartScores: Set<Int> = {
        var values: Set<Int> = [0, 25, 50]
        for number in 1...20 {
            values.insert(number)
            values.insert(number * 2)
            values.insert(number * 3)
        }
        return values
    }()

    private static let reachable: [Int: Set<Int>] = {
        var result: [Int: Set<Int>] = [1: oneDartScores]
        var previous = oneDartScores
        for count in 2...3 {
            var totals: Set<Int> = []
            for partial in previous {
                for dart in oneDartScores { totals.insert(partial + dart) }
            }
            result[count] = totals
            previous = totals
        }
        return result
    }()

    static func isReachable(total: Int, darts: Int) -> Bool {
        reachable[darts]?.contains(total) == true
    }
}

enum CheckoutTable {
    private struct Option {
        let value: Int
        let label: String
    }

    private static let finishes = makeFinishes()

    static func suggestion(for score: Int, doubleOut: Bool, maxDarts: Int = 3) -> String? {
        guard doubleOut, score <= 170, score > 1, maxDarts > 0, let suggestion = finishes[score] else { return nil }
        let dartCount = suggestion.components(separatedBy: " · ").count
        return dartCount <= maxDarts ? suggestion : nil
    }

    private static func makeFinishes() -> [Int: String] {
        let doubles = stride(from: 20, through: 1, by: -1).map { Option(value: $0 * 2, label: "D\($0)") } +
            [Option(value: 50, label: "Bull")]

        // Favor high triples, then bulls, singles and doubles for setup darts.
        let setup = stride(from: 20, through: 1, by: -1).map { Option(value: $0 * 3, label: "T\($0)") } +
            [Option(value: 50, label: "Bull"), Option(value: 25, label: "25")] +
            stride(from: 20, through: 1, by: -1).map { Option(value: $0, label: "S\($0)") } +
            stride(from: 20, through: 1, by: -1).map { Option(value: $0 * 2, label: "D\($0)") }

        var result: [Int: String] = [:]
        for score in 2...170 {
            if let finish = doubles.first(where: { $0.value == score }) {
                result[score] = finish.label
                continue
            }

            var found: String?
            for finish in doubles {
                if let first = setup.first(where: { $0.value + finish.value == score }) {
                    found = "\(first.label) · \(finish.label)"
                    break
                }
            }
            if let found {
                result[score] = found
                continue
            }

            outer: for finish in doubles {
                for first in setup {
                    if let second = setup.first(where: { first.value + $0.value + finish.value == score }) {
                        result[score] = "\(first.label) · \(second.label) · \(finish.label)"
                        break outer
                    }
                }
            }
        }
        return result
    }
}
