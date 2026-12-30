import Foundation
import Testing
@testable import Dart_Counter

@MainActor
struct ModeResultsTests {
    let first = UUID()
    let second = UUID()
    let names = ["Ada", "Leo"]
    let suite = UUID().uuidString
    private var defaults: UserDefaults { UserDefaults(suiteName: suite)! }
    private var sink: ModeResults { ModeResults(defaults: defaults, cloud: nil) }

    @Test func cricketIncludesMissesAndCountsOnlyEarnedMarks() throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        let ledger = sink
        let game = CricketStore(names: ["Ada"], profiles: [first], sink: ledger)
        game.miss()
        game.hit(20, multiplier: 3)
        game.hit(20, multiplier: 3)
        for target in 15...19 { game.hit(target, multiplier: 3) }
        game.hit(25, multiplier: 2)
        #expect(ledger.entries.isEmpty)
        game.hit(25, multiplier: 1)
        game.miss()
        let row = try #require(ledger.entries.first?.players.first)
        #expect(row.darts == 10 && row.hits == 9)
        #expect(row.marks == 21 && row.mpr == 6.3)
        #expect(row.fields[25]?.hits == 2)
        #expect(row.profileID == first && row.won)
    }

    @Test func highscoreKeepsRoundsAndDoesNotTouchX01() throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        let before = MatchHistoryStore.shared.matches.map(\.id)
        let ledger = sink
        let game = HighscoreStore(names: names, rounds: 2, profiles: [first,second], sink: ledger)
        for value in [180.0, 40, 80, 50] { game.value = value; game.submit() }
        game.submit()
        #expect(ledger.entries.count == 1)
        let summary = ModeSummary(.highscore, records: sink.entries, profile: first)
        #expect(summary.record == "260")
        #expect(summary.rows.first?.rounds == [180,80])
        #expect(summary.headToHead(profile: first, rival: second).wins == 1)
        #expect(MatchHistoryStore.shared.matches.map(\.id) == before)
    }

    @Test func shanghaiFinishesEarlyAndKeepsMultipliers() throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        let ledger = sink
        let game = ShanghaiStore(names: names, profiles: [first,nil], sink: ledger)
        [1,3,2].forEach { game.hit($0) }
        let row = try #require(ledger.entries.first?.players.first)
        #expect(row.won && row.shanghai && row.score == 6)
        #expect(row.singles == 1 && row.doubles == 1 && row.triples == 1)
        #expect(row.fields[1]?.hits == 3)
        #expect(ModeSummary(.shanghai, records: ledger.entries, profile: second).rows.isEmpty)
    }

    @Test func killerCountsActualLostLives() throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        let ledger = sink
        let game = KillerStore(names: names, profiles: [first,second], sink: ledger)
        game.multiplier = 3
        game.hit(player: 0)
        game.hit(player: nil)
        game.hit(player: 1)
        let players = try #require(ledger.entries.first?.players)
        #expect(players[0].killerAt == 1)
        #expect(players[0].eliminations == 1 && players[0].hits == 2)
        #expect(players[1].livesLost == 3)
    }

    @Test func bracketDoesNotPromotePendingOpponentsOrCountByes() throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        let ledger = sink
        let cup = CupTournamentStore(results: ledger)
        let ids = (0..<5).map { _ in UUID() }
        cup.create(names: ["A","B","C","D","E"], gameType: .fiveOhOne, doubleOut: true,
                   legsToWin: 1, setsToWin: 1, profiles: ids)
        #expect(cup.tournament?.rounds[1].first?.winner == nil)
        for _ in 0..<5 {
            let duel = try #require(cup.activateNextMatch())
            let winner = try #require(duel.player1)
            cup.completeActiveMatch(winnerName: winner.name)
            cup.completeActiveMatch(winnerName: winner.name)
        }
        #expect(ledger.entries.filter { $0.mode == .duel }.count == 5)
        let final = try #require(ledger.entries.first { $0.mode == .cup })
        #expect(final.players.compactMap(\.placement) == [1,2,3,4,5])
        #expect(final.players.first?.profileID == ids[0])
    }

    @Test func archiveAndCloudMergeByIDNotName() throws {
        defer { defaults.removePersistentDomain(forName: suite) }
        let ledger = sink
        var player = ModePlayer(name: "Ada", profileID: first)
        player.record(target: 1, multiplier: 0)
        player.record(target: 1, multiplier: 1)
        let game = ModeResult(mode: .around, players: [player])
        let guest = ModeResult(mode: .around, players: [ModePlayer(name: "Ada")])
        ledger.add(game)
        let packed = try ModeResults.pack([game, guest, guest])
        let unpacked = try #require(ModeResults.unpack(packed))
        ledger.merge(unpacked, local: false)
        let restored = sink
        #expect(restored.entries.count == 2)
        let stats = ModeSummary(.around, records: restored.entries, profile: first)
        #expect(stats.fields[1]?.rate == 0.5)
        #expect(stats.rows.count == 1)
        #expect(ModeResults.unpack(Data([9,8,7])) == nil)
    }

    @Test func checkoutRatesAndRecordsUseAttemptsNotDarts() {
        var made = ModePlayer(name: "Ada", profileID: first, won: true, score: 90)
        made.fields[90] = TargetCount(attempts: 1, hits: 1)
        var missed = ModePlayer(name: "Ada", profileID: first, score: 90)
        missed.fields[90] = TargetCount(attempts: 1, hits: 0)
        let attempts = [made, missed].map { ModeResult(mode: .checkout, players: [$0]) }
        let stats = ModeSummary(.checkout, records: attempts, profile: first)
        #expect(stats.fields[90]?.rate == 0.5)
        #expect(stats.trend.last?.value == 50)
        #expect(stats.record == "90" && stats.darts == 0)
    }
}

extension ModeResultsTests {
    @Test func cricketTracksIntendedNumbersSeparately() {
        defer { defaults.removePersistentDomain(forName: suite) }
        let game = CricketStore(names: names, profiles: [first, second], sink: sink)
        game.aim = 20
        game.hit(19, multiplier: 3)
        #expect(game.aim == nil)
        game.aim = 20
        game.miss()
        game.aim = 20
        game.hit(20, multiplier: 1)
        let player = game.tracker.players[0]
        #expect(player.intended?[20]?.attempts == 3)
        #expect(player.intended?[20]?.hits == 1)
        #expect(player.fields[19]?.hits == 1)
        #expect(player.hits == 2)
    }

    @Test func aroundCountsBullAndSavesOnlyCompleteRuns() throws {
        var round = PracticeRound(player: ModePlayer(name: "Ada", profileID: first))
        #expect(round.around(false) == nil)
        for _ in 1...20 { #expect(round.around(true) == nil) }
        let completed = round.around(true)
        let result = try #require(completed)
        let row = try #require(result.players.first)
        #expect(row.darts == 22 && row.fields[1]?.attempts == 2)
        #expect(row.fields[25]?.hits == 1)
        #expect(round.around(true) == nil)
        #expect(ModeSummary(.around, records: [result], profile: first).record == "22")
    }

    @Test func bobsCountsDoublesAndAppliesMissPenalty() throws {
        var round = PracticeRound(player: ModePlayer(name: "Ada", profileID: first))
        for _ in 0..<3 { #expect(round.bobs(false) == nil) }
        #expect(round.score == 25)
        for _ in 0..<56 { #expect(round.bobs(true) == nil) }
        let completed = round.bobs(true)
        let result = try #require(completed)
        #expect(result.players.first?.score == 1279)
        #expect(result.players.first?.fields[20]?.rate == 1)
        #expect(result.players.first?.darts == 60)
        #expect(round.bobs(true) == nil)
    }

    @Test func checkoutStoresOriginalTarget() {
        let record = PracticeRound.checkout(player: ModePlayer(name: "Guest"), target: 121, success: false)
        #expect(record.players.first?.score == 121)
        #expect(record.players.first?.fields[121]?.hits == 0)
        #expect(record.players.first?.profileID == nil)
    }
}
