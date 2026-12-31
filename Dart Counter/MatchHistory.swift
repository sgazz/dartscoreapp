import Foundation
import Combine

enum MatchStatus: String, Codable {
    case completed
    case abandoned

    var title: String {
        switch self {
        case .completed: String(localized: "Završena")
        case .abandoned: String(localized: "Prekinuta")
        }
    }
}

struct MatchPlayerResult: Codable, Identifiable {
    var id: String { playerID?.uuidString ?? profileID?.uuidString ?? name }
    let playerID: UUID?
    let profileID: UUID?
    let name: String
    let isBot: Bool?
    let legs: Int
    let average: Double
    let bestVisit: Int
    let dartsThrown: Int
    let sets: Int?
    let firstNineAverage: Double?
    let checkoutPercentage: Double?
    let tonPlus: Int?
    let tonFortyPlus: Int?
    let maximums: Int?
    let highestCheckout: Int?
    var analytics: MatchAnalytics?
}

struct MatchRecord: Codable, Identifiable {
    let id: UUID
    let playedAt: Date
    let gameScore: Int
    let doubleOut: Bool
    let legsToWin: Int
    let setsToWin: Int?
    let winnerName: String
    let players: [MatchPlayerResult]
    let status: MatchStatus?

    var effectiveStatus: MatchStatus { status ?? .completed }

    var shareText: String {
        let outRule = doubleOut ? String(localized: "Double out") : String(localized: "Straight out")
        let rules = String(localized: "\(gameScore) · \(outRule) · \(legsToWin) legova / \(setsToWin ?? 1) setova")
        let results = players.map {
            String(localized: "\($0.name): \($0.sets ?? 0) setova, prosek \(String(format: "%.1f", $0.average)), najbolja runda \($0.bestVisit)")
        }.joined(separator: "\n")
        let outcome = effectiveStatus == .completed ? String(localized: "Pobednik: \(winnerName)") : String(localized: "Partija je prekinuta")
        return "🎯 Dart Counter\n\(rules)\n\(outcome)\n\n\(results)"
    }
}

struct PlayerCareerStats: Identifiable {
    var id: String { name }
    let name: String
    var matches = 0
    var wins = 0
    var averageTotal: Double = 0
    var bestVisit = 0
    var maximums = 0
    var highestCheckout = 0

    var average: Double { matches == 0 ? 0 : averageTotal / Double(matches) }
}

@MainActor
final class MatchHistoryStore: ObservableObject {
    static let shared = MatchHistoryStore()

    @Published private(set) var matches: [MatchRecord] = []
    @Published var lastSaveError: String?
    private let defaultsKey = "dart-counter.match-history.v1"
    private var cloudObserver: AnyCancellable?

    private init() {
        reloadFromSync()
        cloudObserver = NotificationCenter.default.publisher(for: .dartICloudDataDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                guard notification.userInfo?["key"] as? String == self?.defaultsKey else { return }
                self?.reloadFromSync()
            }
    }

    private func reloadFromSync() {
        guard let data = ICloudSync.shared.load(forKey: defaultsKey),
              let saved = try? JSONDecoder().decode([MatchRecord].self, from: data) else { return }
        matches = saved
    }

    func add(game: GameStore) {
        guard let winnerIndex = game.winnerIndex, game.isMatchOver else { return }
        addRecord(game: game, winnerName: game.players[winnerIndex].name, status: .completed)
    }

    func records(for profile: PlayerProfile) -> [MatchRecord] {
        matches.filter { match in
            match.players.contains { $0.profileID == profile.id || ($0.profileID == nil && $0.name.caseInsensitiveCompare(profile.name) == .orderedSame) }
        }
    }

    func importRecords(_ records: [MatchRecord]) {
        var ids = Set(matches.map(\.id))
        matches.append(contentsOf: records.filter { ids.insert($0.id).inserted })
        matches.sort { $0.playedAt > $1.playedAt }
        save()
    }

    func addAbandoned(game: GameStore) {
        let hasProgress = game.players.contains { player in
            player.legs > 0 || player.dartsThrown > 0 || player.score != game.gameType.rawValue
        } || !game.darts.isEmpty
        guard hasProgress, !game.isMatchOver else { return }
        addRecord(game: game, winnerName: "—", status: .abandoned)
    }

    private func addRecord(game: GameStore, winnerName: String, status: MatchStatus) {
        let record = MatchRecord(
            id: UUID(),
            playedAt: Date(),
            gameScore: game.gameType.rawValue,
            doubleOut: game.doubleOut,
            legsToWin: game.legsToWin,
            setsToWin: game.setsToWin,
            winnerName: winnerName,
            players: game.players.map {
                MatchPlayerResult(
                    playerID: $0.id,
                    profileID: $0.profileID,
                    name: $0.name,
                    isBot: $0.botDifficulty != nil,
                    legs: $0.legs,
                    average: $0.threeDartAverage,
                    bestVisit: $0.bestVisit,
                    dartsThrown: $0.dartsThrown
                    , sets: $0.setCount
                    , firstNineAverage: $0.firstNineAverage
                    , checkoutPercentage: $0.checkoutPercentage
                    , tonPlus: $0.tonPlus ?? ($0.analytics == nil ? nil : 0)
                    , tonFortyPlus: $0.tonFortyPlus ?? ($0.analytics == nil ? nil : 0)
                    , maximums: $0.maximums ?? ($0.analytics == nil ? nil : 0)
                    , highestCheckout: $0.highestCheckout
                    , analytics: $0.analytics
                )
            },
            status: status
        )
        matches.insert(record, at: 0)
        save()
        if status == .completed {
            MiniHub.shared.enqueueResult(record, id: record.id, kind: "matches")
        }
    }

    func clear() {
        matches = []
        save()
    }

    func delete(id: UUID) {
        matches.removeAll { $0.id == id }
        save()
    }

    var careerStats: [PlayerCareerStats] {
        var totals: [String: PlayerCareerStats] = [:]
        for match in matches {
            guard match.effectiveStatus == .completed else { continue }
            for player in match.players {
                let key = player.profileID?.uuidString ?? player.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                var stats = totals[key] ?? PlayerCareerStats(name: player.name)
                stats.matches += 1
                stats.wins += match.winnerName.caseInsensitiveCompare(player.name) == .orderedSame ? 1 : 0
                stats.averageTotal += player.average
                stats.bestVisit = max(stats.bestVisit, player.bestVisit)
                stats.maximums += player.maximums ?? 0
                stats.highestCheckout = max(stats.highestCheckout, player.highestCheckout ?? 0)
                totals[key] = stats
            }
        }
        return totals.values.sorted {
            if $0.wins != $1.wins { return $0.wins > $1.wins }
            return $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
        }
    }

    private func save() {
        do {
            let data = try JSONEncoder().encode(matches)
            ICloudSync.shared.save(data, forKey: defaultsKey)
            guard ICloudSync.shared.load(forKey: defaultsKey) == data else {
                lastSaveError = String(localized: "Podaci nisu mogli biti potvrđeni nakon snimanja.")
                return
            }
            lastSaveError = nil
        } catch {
            lastSaveError = String(localized: "Istorija nije sačuvana: \(error.localizedDescription)")
        }
    }
}
