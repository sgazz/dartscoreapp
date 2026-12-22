import Foundation

struct SavedGame: Codable {
    let gameType: GameType
    let doubleOut: Bool
    let legsToWin: Int
    var setsToWin: Int?
    var players: [Player]
    var activePlayerIndex: Int
    var darts: [DartThrow]
    var turnStartScore: Int
    var selectedMultiplier: DartMultiplier
    var message: String?
    var winnerIndex: Int?
    var legStarterIndex: Int?
}

enum ActiveGameStore {
    private static let key = "dart-counter.active-game.v1"

    static func load() -> SavedGame? {
        guard let data = ICloudSync.shared.load(forKey: key) else { return nil }
        return try? JSONDecoder().decode(SavedGame.self, from: data)
    }

    static func save(_ game: SavedGame) {
        guard let data = try? JSONEncoder().encode(game) else { return }
        ICloudSync.shared.save(data, forKey: key)
        #if os(iOS)
        PhoneWatchConnectivity.shared.sendGame(data)
        #endif
    }

    static func clear() {
        ICloudSync.shared.remove(forKey: key)
        #if os(iOS)
        PhoneWatchConnectivity.shared.clearGame()
        #endif
    }
}

struct SetupPreferences: Codable {
    var gameType: GameType
    var playerCount: Int
    var playerNames: [String]
    var startingPlayerIndex: Int
    var doubleOut: Bool
    var legsToWin: Int
    var setsToWin: Int?
}

enum SetupPreferencesStore {
    private static let key = "dart-counter.setup-preferences.v1"

    static func load() -> SetupPreferences? {
        guard let data = ICloudSync.shared.load(forKey: key) else { return nil }
        return try? JSONDecoder().decode(SetupPreferences.self, from: data)
    }

    static func save(_ preferences: SetupPreferences) {
        guard let data = try? JSONEncoder().encode(preferences) else { return }
        ICloudSync.shared.save(data, forKey: key)
    }
}
