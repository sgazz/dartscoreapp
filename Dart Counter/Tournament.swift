import SwiftUI
import Combine

struct CupParticipant: Codable, Identifiable, Hashable {
    let id: UUID
    let name: String
}

struct CupMatch: Codable, Identifiable {
    let id: UUID
    let round: Int
    let position: Int
    var player1: CupParticipant?
    var player2: CupParticipant?
    var winner: CupParticipant?

    var isReady: Bool { player1 != nil && player2 != nil && winner == nil }
}

struct CupTournament: Codable, Identifiable {
    let id: UUID
    let createdAt: Date
    let gameType: GameType
    let doubleOut: Bool
    let legsToWin: Int
    let setsToWin: Int
    var rounds: [[CupMatch]]
    var activeMatchID: UUID?

    var champion: CupParticipant? { rounds.last?.first?.winner }
    var nextMatch: CupMatch? { rounds.flatMap { $0 }.first(where: \.isReady) }
}

@MainActor
final class CupTournamentStore: ObservableObject {
    static let shared = CupTournamentStore()

    @Published private(set) var tournament: CupTournament?
    private let key = "dart-counter.cup.v1"
    private var observer: AnyCancellable?

    private init() {
        reload()
        observer = NotificationCenter.default.publisher(for: .dartICloudDataDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                guard note.userInfo?["key"] as? String == self?.key else { return }
                self?.reload()
            }
    }

    func create(names: [String], gameType: GameType, doubleOut: Bool, legsToWin: Int, setsToWin: Int) {
        let players = names.map { CupParticipant(id: UUID(), name: $0) }
        var bracketSize = 2
        while bracketSize < players.count { bracketSize *= 2 }
        let firstRoundMatches = bracketSize / 2

        var opening: [CupMatch] = []
        for index in 0..<firstRoundMatches {
            let first = players[index]
            let secondIndex = firstRoundMatches + index
            let second = players.indices.contains(secondIndex) ? players[secondIndex] : nil
            opening.append(CupMatch(id: UUID(), round: 0, position: index, player1: first, player2: second, winner: nil))
        }

        var rounds = [opening]
        var matchCount = firstRoundMatches / 2
        var round = 1
        while matchCount >= 1 {
            rounds.append((0..<matchCount).map { CupMatch(id: UUID(), round: round, position: $0, player1: nil, player2: nil, winner: nil) })
            matchCount /= 2
            round += 1
        }

        tournament = CupTournament(id: UUID(), createdAt: Date(), gameType: gameType, doubleOut: doubleOut, legsToWin: legsToWin, setsToWin: setsToWin, rounds: rounds, activeMatchID: nil)
        resolveByes()
        save()
    }

    func gameForNextMatch() -> GameStore? {
        guard var cup = tournament else { return nil }
        let match: CupMatch?
        if let activeID = cup.activeMatchID {
            match = cup.rounds.flatMap { $0 }.first { $0.id == activeID }
        } else {
            match = cup.nextMatch
            cup.activeMatchID = match?.id
            tournament = cup
            save()
        }
        guard let match, let first = match.player1, let second = match.player2 else { return nil }
        return GameStore(gameType: cup.gameType, playerNames: [first.name, second.name], doubleOut: cup.doubleOut, legsToWin: cup.legsToWin, setsToWin: cup.setsToWin, startingPlayerIndex: 0)
    }

    func completeActiveMatch(winnerName: String) {
        guard var cup = tournament, let activeID = cup.activeMatchID else { return }
        for roundIndex in cup.rounds.indices {
            guard let matchIndex = cup.rounds[roundIndex].firstIndex(where: { $0.id == activeID }) else { continue }
            let match = cup.rounds[roundIndex][matchIndex]
            guard let winner = [match.player1, match.player2].compactMap({ $0 }).first(where: { $0.name.caseInsensitiveCompare(winnerName) == .orderedSame }) else { return }
            cup.rounds[roundIndex][matchIndex].winner = winner
            cup.activeMatchID = nil
            tournament = cup
            advance(winner, fromRound: roundIndex, position: match.position)
            resolveByes()
            save()
            return
        }
    }

    func clear() {
        tournament = nil
        ICloudSync.shared.remove(forKey: key)
    }

    private func advance(_ player: CupParticipant, fromRound round: Int, position: Int) {
        guard var cup = tournament, round + 1 < cup.rounds.count else { return }
        let destination = position / 2
        if position.isMultiple(of: 2) { cup.rounds[round + 1][destination].player1 = player }
        else { cup.rounds[round + 1][destination].player2 = player }
        tournament = cup
    }

    private func resolveByes() {
        guard var cup = tournament else { return }
        var changed = true
        while changed {
            changed = false
            for roundIndex in cup.rounds.indices.dropLast() {
                for matchIndex in cup.rounds[roundIndex].indices {
                    let match = cup.rounds[roundIndex][matchIndex]
                    let players = [match.player1, match.player2].compactMap { $0 }
                    guard players.count == 1, match.winner == nil else { continue }
                    let winner = players[0]
                    cup.rounds[roundIndex][matchIndex].winner = winner
                    let destination = match.position / 2
                    if match.position.isMultiple(of: 2) { cup.rounds[roundIndex + 1][destination].player1 = winner }
                    else { cup.rounds[roundIndex + 1][destination].player2 = winner }
                    changed = true
                }
            }
        }
        tournament = cup
    }

    private func reload() {
        guard let data = ICloudSync.shared.load(forKey: key), let saved = try? JSONDecoder().decode(CupTournament.self, from: data) else { return }
        tournament = saved
    }

    private func save() {
        guard let tournament, let data = try? JSONEncoder().encode(tournament) else { return }
        ICloudSync.shared.save(data, forKey: key)
    }
}

struct CupRootView: View {
    @ObservedObject private var store = CupTournamentStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var game: GameStore?
    @State private var confirmNewCup = false

    var body: some View {
        NavigationStack {
            Group {
                if let game {
                    GameView(store: game) { finish(game) }
                } else if let tournament = store.tournament {
                    CupBracketView(tournament: tournament) { game = store.gameForNextMatch() }
                } else {
                    CupSetupView()
                }
            }
            .navigationTitle(game == nil ? "Kup" : "Kup duel")
            .toolbar {
                if game == nil {
                    ToolbarItem(placement: .cancellationAction) { Button("Gotovo") { dismiss() } }
                    if store.tournament != nil {
                        ToolbarItem(placement: .secondaryAction) { Button("Novi kup", systemImage: "arrow.counterclockwise") { confirmNewCup = true } }
                    }
                }
            }
        }
        .confirmationDialog("Započeti novi kup?", isPresented: $confirmNewCup) {
            Button("Obriši trenutni kup", role: .destructive) { store.clear() }
            Button("Otkaži", role: .cancel) {}
        }
        .frame(idealWidth: 1050, idealHeight: 760)
    }

    private func finish(_ game: GameStore) {
        if game.isMatchOver, let winnerIndex = game.winnerIndex {
            store.completeActiveMatch(winnerName: game.players[winnerIndex].name)
        }
        self.game = nil
    }
}

private struct CupSetupView: View {
    @ObservedObject private var profiles = PlayerProfileStore.shared
    @State private var count = 8
    @State private var names = (1...32).map { "Igrač \($0)" }
    @State private var gameType: GameType = .fiveOhOne
    @State private var doubleOut = true
    @State private var legsToWin = 1
    @State private var setsToWin = 1

    private var enteredNames: [String] { (0..<count).map { names[$0].trimmingCharacters(in: .whitespacesAndNewlines) } }
    private var valid: Bool { enteredNames.allSatisfy { !$0.isEmpty } && Set(enteredNames.map { $0.lowercased() }).count == count }

    var body: some View {
        Form {
            Section("FORMAT KUPA") {
                Stepper("Broj igrača: \(count)", value: $count, in: 2...32)
                Picker("Igra", selection: $gameType) { ForEach(GameType.allCases) { Text($0.title).tag($0) } }
                Toggle("Double out", isOn: $doubleOut)
                Picker("Legovi", selection: $legsToWin) { ForEach(1...3, id: \.self) { Text("Prvi do \($0)").tag($0) } }
                Picker("Setovi", selection: $setsToWin) { ForEach(1...3, id: \.self) { Text("Prvi do \($0)").tag($0) } }
            }
            Section("IGRAČI") {
                ForEach(0..<count, id: \.self) { index in
                    TextField("Igrač \(index + 1)", text: $names[index])
                }
                if !profiles.profiles.isEmpty {
                    Text("Možeš koristiti imena iz sačuvanih profila.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section {
                Button("Napravi kostur", systemImage: "trophy.fill") {
                    CupTournamentStore.shared.create(names: enteredNames, gameType: gameType, doubleOut: doubleOut, legsToWin: legsToWin, setsToWin: setsToWin)
                }
                .disabled(!valid)
            } footer: {
                Text(valid ? "Parovi se formiraju redosledom unosa; slobodna mesta automatski prolaze dalje." : "Sva imena moraju biti popunjena i jedinstvena.")
            }
        }
    }
}

private struct CupBracketView: View {
    let tournament: CupTournament
    let playNext: () -> Void

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 16) {
                if let champion = tournament.champion {
                    Label("Šampion: \(champion.name)", systemImage: "trophy.fill")
                        .font(.title2.bold()).foregroundStyle(.yellow).padding(.top)
                } else if let next = tournament.nextMatch {
                    Button("Igraj: \(next.player1?.name ?? "") – \(next.player2?.name ?? "")", systemImage: "play.fill", action: playNext)
                        .buttonStyle(.borderedProminent).tint(.red).controlSize(.large).padding(.top)
                }
                ScrollView([.horizontal, .vertical]) {
                    HStack(alignment: .top, spacing: 22) {
                        ForEach(tournament.rounds.indices, id: \.self) { round in
                            VStack(spacing: 12) {
                                Text(roundTitle(round, total: tournament.rounds.count)).font(.headline).foregroundStyle(.secondary)
                                ForEach(tournament.rounds[round]) { match in
                                    CupMatchCard(match: match, active: match.id == tournament.activeMatchID)
                                }
                            }
                            .frame(width: 220)
                        }
                    }
                    .padding()
                }
            }
        }
    }

    private func roundTitle(_ round: Int, total: Int) -> String {
        let remaining = total - round
        if remaining == 1 { return "FINALE" }
        if remaining == 2 { return "POLUFINALE" }
        if remaining == 3 { return "ČETVRTFINALE" }
        return "KOLO \(round + 1)"
    }
}

private struct CupMatchCard: View {
    let match: CupMatch
    let active: Bool

    var body: some View {
        VStack(spacing: 0) {
            row(match.player1)
            Divider()
            row(match.player2)
        }
        .background(active ? Color.orange.opacity(0.18) : Color.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(active ? .orange : .white.opacity(0.12)))
    }

    private func row(_ player: CupParticipant?) -> some View {
        HStack {
            Text(player?.name ?? "—").lineLimit(1)
            Spacer()
            if player?.id == match.winner?.id { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
        }
        .font(.subheadline.weight(player?.id == match.winner?.id ? .bold : .regular))
        .padding(10)
    }
}
