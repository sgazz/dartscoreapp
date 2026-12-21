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

    static func applyPendingVisit(to game: GameStore?) {
        guard let game,
              let data = ICloudSync.shared.load(forKey: key),
              let visit = try? JSONDecoder().decode(WatchVisit.self, from: data),
              game.activePlayer.id == visit.activePlayerID else { return }
        _ = game.enterVisit(total: visit.total, dartsUsed: visit.dartsUsed, finishedOnDouble: visit.finishedOnDouble)
        ICloudSync.shared.remove(forKey: key)
    }
}
