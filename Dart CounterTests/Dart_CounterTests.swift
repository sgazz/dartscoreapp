//
//  Dart_CounterTests.swift
//  Dart CounterTests
//
//  Created by Gazza on 27. 12. 2026..
//

import Foundation
import Testing
import SwiftUI
@testable import Dart_Counter

@MainActor
struct Dart_CounterTests {
    @Test func sharedProfileRoundTripPreservesHistoryAndAnalytics() throws {
        let profile = PlayerProfile(id: UUID(), name: "Shared player", colorIndex: 1, createdAt: Date(), avatarSymbol: "star.fill", photoData: Data([1, 2]))
        let record = MatchRecord(id: UUID(), playedAt: Date(), gameScore: 501, doubleOut: true, legsToWin: 1, setsToWin: 1, winnerName: profile.name, players: [MatchPlayerResult(playerID: UUID(), profileID: profile.id, name: profile.name, isBot: false, legs: 1, average: 60, bestVisit: 180, dartsThrown: 25, sets: 1, firstNineAverage: 80, checkoutPercentage: 50, tonPlus: 2, tonFortyPlus: 1, maximums: 1, highestCheckout: 100, analytics: MatchAnalytics())], status: .completed)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(PlayerProfileFile(profile: profile, matches: [record]))
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let restored = try decoder.decode(PlayerProfileFile.self, from: data)
        #expect(restored.profile.id == profile.id)
        #expect(restored.profile.photoData == profile.photoData)
        #expect(restored.matches?.first?.id == record.id)
        #expect(restored.matches?.first?.players.first?.average == 60)
        #expect(restored.matches?.first?.players.first?.analytics != nil)
        #expect(restored.formatVersion == 2)
    }
    private func makeGame(doubleOut: Bool = true) -> GameStore {
        GameStore(gameType: .threeOhOne, playerNames: ["Player", "Opponent"], doubleOut: doubleOut, legsToWin: 1, setsToWin: 1, startingPlayerIndex: 0)
    }

    private func waitForTransition(_ game: GameStore) async throws {
        for _ in 0..<30 {
            if !game.isTransitioning { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(game.isTransitioning == false)
    }

    @Test func normalDartEntryUpdatesScore() {
        let game = makeGame()
        game.throwDart(segment: 20)
        #expect(game.activePlayer.score == 281)
        #expect(game.darts.count == 1)
        #expect(game.turnTotal == 20)
    }

    @Test func undoRestoresPreviousDartAndMultiplier() {
        let game = makeGame()
        game.selectedMultiplier = .triple
        game.throwDart(segment: 20)
        game.selectedMultiplier = .double
        game.undo()
        #expect(game.activePlayer.score == 301)
        #expect(game.darts.isEmpty)
        #expect(game.selectedMultiplier == .triple)
    }

    @Test func threeDartVisitAdvancesToNextPlayer() async throws {
        let game = makeGame()
        game.throwDart(segment: 1)
        game.throwDart(segment: 1)
        game.throwDart(segment: 1)
        try await Task.sleep(for: .milliseconds(350))
        #expect(game.activePlayerIndex == 1)
        #expect(game.darts.isEmpty)
        #expect(game.players[0].score == 298)
    }

    @Test func visitEntryRejectsImpossibleTotal() {
        let game = makeGame()
        let error = game.enterVisit(total: 181, dartsUsed: 3, finishedOnDouble: false)
        #expect(error != nil)
        #expect(game.activePlayer.score == 301)
    }

    @Test func doubleOutRequiresDouble() {
        let game = makeGame()
        let error = game.enterVisit(total: 301, dartsUsed: 3, finishedOnDouble: false)
        #expect(error != nil)
        #expect(game.winnerIndex == nil)
    }

    @Test func bustRestoresTurnStartScore() async throws {
        let game = makeGame()

        let firstVisitError = game.enterVisit(total: 180, dartsUsed: 3, finishedOnDouble: false)
        #expect(firstVisitError == nil)
        try await waitForTransition(game)
        let opponentVisitError = game.enterVisit(total: 0, dartsUsed: 3, finishedOnDouble: false)
        #expect(opponentVisitError == nil)
        try await waitForTransition(game)

        game.selectedMultiplier = .triple
        game.throwDart(segment: 20)
        game.throwDart(segment: 20)
        game.throwDart(segment: 20)

        #expect(game.activePlayer.score == 121)
        #expect(game.message == "Bust")
    }

    @Test func successfulCheckoutCompletesLeg() async throws {
        let game = makeGame()

        _ = game.enterVisit(total: 180, dartsUsed: 3, finishedOnDouble: false)
        try await waitForTransition(game)
        _ = game.enterVisit(total: 0, dartsUsed: 3, finishedOnDouble: false)
        try await waitForTransition(game)
        _ = game.enterVisit(total: 81, dartsUsed: 3, finishedOnDouble: false)
        try await waitForTransition(game)
        _ = game.enterVisit(total: 0, dartsUsed: 3, finishedOnDouble: false)
        try await waitForTransition(game)

        game.selectedMultiplier = .double
        game.throwDart(segment: 20)

        #expect(game.activePlayer.score == 0)
        #expect(game.winnerIndex == 0)
        #expect(game.players[0].legs == 1)
    }

    @Test func undoAfterBustRestoresStateBeforeBustDart() async throws {
        let game = makeGame()

        _ = game.enterVisit(total: 180, dartsUsed: 3, finishedOnDouble: false)
        try await waitForTransition(game)
        _ = game.enterVisit(total: 0, dartsUsed: 3, finishedOnDouble: false)
        try await waitForTransition(game)

        game.selectedMultiplier = .triple
        game.throwDart(segment: 20)
        game.throwDart(segment: 20)
        try await waitForTransition(game)
        game.undo()

        #expect(game.activePlayer.score == 61)
        #expect(game.darts.count == 1)
        #expect(game.winnerIndex == nil)
    }

    @Test func undoAfterBotTurnDoesNotReplayBotTurn() async throws {
        let game = GameStore(gameType: .threeOhOne, playerNames: ["Player", "Bot"], doubleOut: true, legsToWin: 1, setsToWin: 1, startingPlayerIndex: 0, botDifficulty: .beginner)

        game.throwDart(segment: 1)
        game.throwDart(segment: 1)
        game.throwDart(segment: 1)
        try await Task.sleep(for: .seconds(2.5))
        game.undo()
        let scoreAfterUndo = game.activePlayer.score
        try await Task.sleep(for: .seconds(1.0))

        #expect(game.activePlayerIndex == 0)
        #expect(game.activePlayer.score == scoreAfterUndo)
    }

    @Test func playerProfileCanBeCreatedAndDeleted() {
        let store = PlayerProfileStore.shared
        let name = "Test Profile (UUID().uuidString)"
        defer {
            if let profile = store.profiles.first(where: { $0.name == name }) {
                store.delete(id: profile.id)
            }
        }

        #expect(store.add(name: name, colorIndex: 0, avatarSymbol: "person.fill", photoData: nil))
        #expect(store.profiles.contains(where: { $0.name == name }))
    }

    @Test func duplicateProfileNamesAreRejectedCaseInsensitively() {
        let store = PlayerProfileStore.shared
        let name = "Duplicate Profile (UUID().uuidString)"
        defer {
            store.profiles.filter { $0.name.caseInsensitiveCompare(name) == .orderedSame }
                .forEach { store.delete(id: $0.id) }
        }

        #expect(store.add(name: name, colorIndex: 0, avatarSymbol: "person.fill", photoData: nil))
        #expect(!store.add(name: name.uppercased(), colorIndex: 1, avatarSymbol: "star.fill", photoData: nil))
    }

    @Test func newGameLinksPlayerToExistingProfile() {
        let store = PlayerProfileStore.shared
        let name = "Linked Profile (UUID().uuidString)"
        defer {
            if let profile = store.profiles.first(where: { $0.name == name }) {
                store.delete(id: profile.id)
            }
        }

        #expect(store.add(name: name, colorIndex: 0, avatarSymbol: "person.fill", photoData: nil))
        let game = GameStore(gameType: .threeOhOne, playerNames: [name, "Opponent"], doubleOut: true, legsToWin: 1, setsToWin: 1, startingPlayerIndex: 0)

        #expect(game.players[0].profileID == store.profiles.first(where: { $0.name == name })?.id)
    }
}

@MainActor
struct MatchNavigationTests {
    @Test func pausedDuelRestoresOnlyItsOwnDarts() throws {
        let first = UUID()
        let second = UUID()
        defer { CupSnapshot.remove(first); CupSnapshot.remove(second) }
        let game = GameStore(gameType: .fiveOhOne, playerNames: ["A", "B"], doubleOut: true,
                             legsToWin: 2, setsToWin: 1, startingPlayerIndex: 0, cupMatchID: first)
        game.selectedMultiplier = .triple
        game.throwDart(segment: 20)
        game.pauseForNavigation()
        let saved = try #require(CupSnapshot.load(first))
        let resumed = try #require(GameStore(saved: saved, cupMatchID: first))
        #expect(resumed.turnTotal == 60)
        #expect(resumed.activePlayer.score == 441)
        #expect(CupSnapshot.load(second) == nil)
    }

    @Test func backDuringTurnTransitionAdvancesOnlyOnce() async throws {
        let id = UUID()
        defer { CupSnapshot.remove(id) }
        let game = GameStore(gameType: .fiveOhOne, playerNames: ["A", "B"], doubleOut: true,
                             legsToWin: 2, setsToWin: 1, startingPlayerIndex: 0, cupMatchID: id)
        for _ in 0..<3 { game.throwDart(segment: 20) }
        #expect(game.isTransitioning)
        game.pauseForNavigation()
        game.resumeAfterNavigation()
        try await Task.sleep(for: .milliseconds(400))
        #expect(!game.isTransitioning)
        #expect(game.activePlayerIndex == 1)
        #expect(game.darts.isEmpty)
        #expect(game.players[0].score == 441)
        #expect(CupSnapshot.load(id)?.activePlayerIndex == 1)
    }
}
