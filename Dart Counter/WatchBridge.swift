import Foundation

struct WatchVisit: Codable {
    let id: UUID
    let activePlayerID: UUID
    let total: Int
    let dartsUsed: Int
    let finishedOnDouble: Bool
    let createdAt: Date
}

@MainActor
enum WatchBridge {
    static let key = "dart-counter.watch-visit.v1"
    private static let lastVisitKey = "dart-counter.last-watch-visit-id"

    static func applyPendingVisit(to game: GameStore?) {
        guard let game,
              let data = ICloudSync.shared.load(forKey: key),
              let visit = try? JSONDecoder().decode(WatchVisit.self, from: data) else { return }
        apply(visit, to: game)
        ICloudSync.shared.remove(forKey: key)
    }

    static func applyReceivedData(_ data: Data, to game: GameStore?) {
        guard let game, let visit = try? JSONDecoder().decode(WatchVisit.self, from: data) else { return }
        apply(visit, to: game)
    }

    private static func apply(_ visit: WatchVisit, to game: GameStore) {
        guard game.activePlayer.id == visit.activePlayerID,
              UserDefaults.standard.string(forKey: lastVisitKey) != visit.id.uuidString else { return }
        guard game.enterVisit(total: visit.total, dartsUsed: visit.dartsUsed, finishedOnDouble: visit.finishedOnDouble) == nil else { return }
        UserDefaults.standard.set(visit.id.uuidString, forKey: lastVisitKey)
    }
}
