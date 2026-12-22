import SwiftUI
import Combine

enum GameType: Int, CaseIterable, Identifiable, Codable {
    case threeOhOne = 301
    case fiveOhOne = 501
    case sevenOhOne = 701

    var id: Int { rawValue }
    var title: String { "\(rawValue)" }
}

struct Player: Identifiable, Equatable, Codable {
    var id = UUID()
    var profileID: UUID?
    var name: String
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
        case .single: "Single"
        case .double: "Double"
        case .triple: "Triple"
        }
    }
}

struct DartThrow: Identifiable, Equatable, Codable {
    var id = UUID()
    let segment: Int
    let multiplier: DartMultiplier

    var value: Int { segment * multiplier.rawValue }
    var label: String {
        if segment == 0 { return "Miss" }
        if segment == 25 { return multiplier == .double ? "Bull" : "25" }
        return "\(multiplier.shortName)\(segment)"
    }
}

struct TurnSnapshot {
    let players: [Player]
    let activePlayerIndex: Int
    let darts: [DartThrow]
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
    private var transitionTask: Task<Void, Never>?

    init(gameType: GameType, playerNames: [String], doubleOut: Bool, legsToWin: Int, setsToWin: Int, startingPlayerIndex: Int) {
        self.gameType = gameType
        self.doubleOut = doubleOut
        self.legsToWin = legsToWin
        self.setsToWin = setsToWin
        self.players = playerNames.map { name in
            Player(
                profileID: PlayerProfileStore.shared.profiles.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })?.id,
                name: name,
                score: gameType.rawValue
            )
        }
        self.legStarterIndex = min(max(0, startingPlayerIndex), max(0, playerNames.count - 1))
        self.activePlayerIndex = self.legStarterIndex
        self.turnStartScore = gameType.rawValue
        persist()
    }

    init?(saved: SavedGame) {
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
    }

    var activePlayer: Player { players[activePlayerIndex] }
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
            message = "Bust"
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
                message = "Bust — potreban je double"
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
        guard let snapshot = history.popLast() else { return }
        transitionTask?.cancel()
        isTransitioning = false
        players = snapshot.players
        activePlayerIndex = snapshot.activePlayerIndex
        darts = snapshot.darts
        turnStartScore = snapshot.turnStartScore
        message = snapshot.message
        winnerIndex = snapshot.winnerIndex
        FeedbackManager.shared.play(.selection)
        persist()
    }

    func nextLeg() {
        transitionTask?.cancel()
        isTransitioning = false
        if let winnerIndex, players[winnerIndex].legs >= legsToWin {
            for index in players.indices { players[index].legs = 0 }
        }
        let nextStarter = (legStarterIndex + 1) % players.count
        legStarterIndex = nextStarter
        for index in players.indices { players[index].score = gameType.rawValue }
        activePlayerIndex = nextStarter
        turnStartScore = gameType.rawValue
        darts = []
        history = []
        winnerIndex = nil
        message = nil
        selectedMultiplier = .single
        persist()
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
        }
        activePlayerIndex = legStarterIndex
        turnStartScore = gameType.rawValue
        darts = []
        history = []
        winnerIndex = nil
        message = nil
        selectedMultiplier = .single
        persist()
    }

    func abandonMatch() {
        transitionTask?.cancel()
        MatchHistoryStore.shared.addAbandoned(game: self)
        ActiveGameStore.clear()
    }

    private func saveSnapshot() {
        history.append(TurnSnapshot(
            players: players,
            activePlayerIndex: activePlayerIndex,
            darts: darts,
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
        }
    }

    func enterVisit(total: Int, dartsUsed: Int, finishedOnDouble: Bool) -> String? {
        guard winnerIndex == nil, !isTransitioning, darts.isEmpty else { return "Sačekaj sledeću rundu." }
        guard (0...180).contains(total) else { return "Runda mora biti između 0 i 180." }
        guard (1...3).contains(dartsUsed) else { return "Izaberi broj strelica." }
        guard DartScoring.isReachable(total: total, darts: dartsUsed) else {
            return "\(total) nije moguć sa \(dartsUsed) strelice."
        }

        let remaining = turnStartScore - total
        if remaining == 0 && doubleOut && !finishedOnDouble {
            return "Potvrdi da je poslednja strelica bila double."
        }

        saveSnapshot()
        defer { persist() }

        if remaining < 0 || (doubleOut && remaining == 1) {
            players[activePlayerIndex].score = turnStartScore
            recordVisit(scored: 0, dartsUsed: dartsUsed)
            message = "Bust"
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
        message = "Runda  \(total)"
        finishTurn(after: 0.25)
        return nil
    }

    func enterRemaining(_ remaining: Int, dartsUsed: Int, finishedOnDouble: Bool) -> String? {
        guard remaining >= 0 else { return "Preostali rezultat ne može biti negativan." }
        guard remaining <= activePlayer.score else { return "Preostali rezultat mora biti manji od trenutnog." }
        let total = activePlayer.score - remaining
        guard total <= 180 else { return "Jednom rundom može se skinuti najviše 180." }
        return enterVisit(total: total, dartsUsed: dartsUsed, finishedOnDouble: finishedOnDouble)
    }

    private func recordVisit(scored: Int, dartsUsed: Int? = nil) {
        let used = dartsUsed ?? darts.count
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
        players[activePlayerIndex].legs += 1
        if players[activePlayerIndex].legs >= legsToWin {
            players[activePlayerIndex].sets = players[activePlayerIndex].setCount + 1
        }
        winnerIndex = activePlayerIndex
        FeedbackManager.shared.play(.success)
        if isMatchOver { message = "Meč za \(activePlayer.name)!"; MatchHistoryStore.shared.add(game: self) }
        else if players[activePlayerIndex].legs >= legsToWin { message = "Set za \(activePlayer.name)!" }
        else { message = "Leg za \(activePlayer.name)!" }
    }

    private func persist() {
        if isMatchOver {
            ActiveGameStore.clear()
            return
        }
        ActiveGameStore.save(SavedGame(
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
        ))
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
