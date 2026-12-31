import Foundation
import Testing
@testable import Dart_Counter

@MainActor
struct LiveStatisticsTests {
    @Test func oldRowsRemainReadable() throws {
        let row = ModePlayer(name: "A")
        let data = try JSONEncoder().encode(row)
        #expect(!String(decoding: data, as: UTF8.self).contains("closedFields"))
        let copy = try JSONDecoder().decode(ModePlayer.self, from: data)
        #expect(copy.closedFields == nil && copy.attacks == nil && copy.elapsedSeconds == nil)
    }

    @Test func liveCounters() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let sink = ModeResults(defaults: defaults, cloud: nil)
        let cricket = CricketStore(names: ["A","B"], sink: sink)
        cricket.hit(20, multiplier: 3)
        cricket.hit(20, multiplier: 1)
        #expect(cricket.tracker.players[0].closedFields == 1)
        let killer = KillerStore(names: ["A","B"], sink: sink)
        killer.multiplier = 3
        killer.hit(player: 0)
        killer.hit(player: nil)
        killer.multiplier = 1
        killer.hit(player: 1)
        #expect(killer.tracker.players[0].attacks == 2)
        #expect(killer.tracker.players[0].attackHits == 1)
        #expect(sink.entries.isEmpty)
    }

    @Test func roundsAndClock() throws {
        var player = ModePlayer(name: "A")
        player.rounds = [10, 30]
        let snapshot = ModeSnapshot(.highscore, [player], scores: [40])
        #expect(snapshot.rows.first?.metrics.map { $0.1 } == ["40","20","30","2"])
        var clock = PracticeRound(player: ModePlayer(name: "A"))
        for _ in 1...20 { _ = clock.around(true) }
        let finished = clock.around(true)
        let result = try #require(finished)
        #expect(result.players.first?.elapsedSeconds != nil)
    }
}
