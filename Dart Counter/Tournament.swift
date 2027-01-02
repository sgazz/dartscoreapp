import SwiftUI
import Combine

struct CupParticipant: Codable, Identifiable, Hashable {
    let id: UUID
    let name: String
    var profileID: UUID?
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

enum CupSnapshot {
    private static func key(_ id: UUID) -> String { "dart-counter.duel." + id.uuidString }

    static func save(_ snapshot: SavedGame, for id: UUID) {
        if let data = try? JSONEncoder().encode(snapshot) {
            UserDefaults.standard.set(data, forKey: key(id))
        }
    }

    static func load(_ id: UUID) -> SavedGame? {
        guard let data = UserDefaults.standard.data(forKey: key(id)) else { return nil }
        return try? JSONDecoder().decode(SavedGame.self, from: data)
    }

    static func remove(_ id: UUID) { UserDefaults.standard.removeObject(forKey: key(id)) }
}

struct CupTournament: Codable, Identifiable {
    let id: UUID
    let createdAt: Date
    let gameType: GameType
    let doubleOut: Bool
    let legsToWin: Int
    let setsToWin: Int
    var rounds: [[CupMatch]]
    var thirdPlaceMatch: CupMatch?
    var activeMatchID: UUID?

    var champion: CupParticipant? { rounds.last?.first?.winner }
    var nextMatch: CupMatch? {
        let preliminary = rounds.dropLast().flatMap { $0 }.first(where: \.isReady)
        return preliminary ?? (thirdPlaceMatch?.isReady == true ? thirdPlaceMatch : nil) ?? rounds.last?.first(where: \.isReady)
    }
}

@MainActor
final class CupTournamentStore: ObservableObject {
    static let shared = CupTournamentStore()

    @Published private(set) var tournament: CupTournament?
    private let key = "dart-counter.cup.v1"
    private var observer: AnyCancellable?

    private let results: ModeResults
    private let persistent: Bool

    init(results: ModeResults? = nil) {
        self.results = results ?? .shared
        persistent = results == nil
        guard persistent else { return }
        reload()
        observer = NotificationCenter.default.publisher(for: .dartICloudDataDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                guard note.userInfo?["key"] as? String == self?.key else { return }
                self?.reload()
            }
    }

    func create(names: [String], gameType: GameType, doubleOut: Bool, legsToWin: Int, setsToWin: Int, profiles: [UUID?] = []) {
        let players = names.enumerated().map { index, name in
            CupParticipant(id: UUID(), name: name, profileID: profiles.indices.contains(index) ? profiles[index] : nil)
        }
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

        tournament = CupTournament(id: UUID(), createdAt: Date(), gameType: gameType, doubleOut: doubleOut, legsToWin: legsToWin, setsToWin: setsToWin, rounds: rounds, thirdPlaceMatch: nil, activeMatchID: nil)
        resolveByes()
        save()
    }

    func activateNextMatch() -> CupMatch? {
        guard var cup = tournament else { return nil }
        let match: CupMatch?
        if let activeID = cup.activeMatchID {
            match = cup.rounds.flatMap { $0 }.first { $0.id == activeID } ?? (cup.thirdPlaceMatch?.id == activeID ? cup.thirdPlaceMatch : nil)
        } else {
            match = cup.nextMatch
            cup.activeMatchID = match?.id
            tournament = cup
            save()
        }
        return match
    }

    func gameForNextMatch() -> GameStore? {
        guard let match = activateNextMatch(), let cup = tournament,
              let first = match.player1, let second = match.player2 else { return nil }
        if usesFullScreens, let saved = CupSnapshot.load(match.id),
           let resumed = GameStore(saved: saved, cupMatchID: match.id) {
            return resumed
        }
        return GameStore(gameType: cup.gameType, playerNames: [first.name, second.name], doubleOut: cup.doubleOut, legsToWin: cup.legsToWin, setsToWin: cup.setsToWin, startingPlayerIndex: 0, cupMatchID: usesFullScreens ? match.id : nil)
    }

    func completeActiveMatch(winnerName: String) {
        guard var cup = tournament, let activeID = cup.activeMatchID else { return }
        if var thirdPlace = cup.thirdPlaceMatch, thirdPlace.id == activeID {
            guard let winner = [thirdPlace.player1, thirdPlace.player2].compactMap({ $0 }).first(where: { $0.name.caseInsensitiveCompare(winnerName) == .orderedSame }) else { return }
            record(duel: thirdPlace, winner: winner, cup: cup)
            thirdPlace.winner = winner
            cup.thirdPlaceMatch = thirdPlace
            cup.activeMatchID = nil
            tournament = cup
            save()
            return
        }
        for roundIndex in cup.rounds.indices {
            guard let matchIndex = cup.rounds[roundIndex].firstIndex(where: { $0.id == activeID }) else { continue }
            let match = cup.rounds[roundIndex][matchIndex]
            guard let winner = [match.player1, match.player2].compactMap({ $0 }).first(where: { $0.name.caseInsensitiveCompare(winnerName) == .orderedSame }) else { return }
            record(duel: match, winner: winner, cup: cup)
            cup.rounds[roundIndex][matchIndex].winner = winner
            cup.activeMatchID = nil
            tournament = cup
            advance(winner, fromRound: roundIndex, position: match.position)
            resolveByes()
            updateThirdPlaceMatch()
            if let summary = tournament?.standings() { results.add(summary) }
            save()
            return
        }
    }

    private func record(duel: CupMatch, winner: CupParticipant, cup: CupTournament) {
        guard let first = duel.player1, let second = duel.player2 else { return }
        let players = [first, second].map {
            ModePlayer(name: $0.name, profileID: $0.profileID, won: $0.id == winner.id)
        }
        results.add(ModeResult(id: duel.id, mode: .duel, players: players, tournamentID: cup.id))
    }

    func clear() {
        if usesFullScreens, let id = tournament?.activeMatchID { CupSnapshot.remove(id) }
        tournament = nil
        if persistent { ICloudSync.shared.remove(forKey: key) }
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
        // Only the seeded round can have byes. Later empty slots await another duel.
        guard cup.rounds.count > 1 else { return }
        for index in cup.rounds[0].indices {
            let match = cup.rounds[0][index]
            guard match.winner == nil, let player = match.player1, match.player2 == nil else { continue }
            cup.rounds[0][index].winner = player
            if index.isMultiple(of: 2) { cup.rounds[1][index / 2].player1 = player }
            else { cup.rounds[1][index / 2].player2 = player }
        }
        tournament = cup
    }

    private func updateThirdPlaceMatch() {
        guard var cup = tournament, cup.rounds.count >= 2 else { return }
        let semifinals = cup.rounds[cup.rounds.count - 2]
        guard semifinals.count == 2, semifinals.allSatisfy({ $0.winner != nil }) else { return }
        let losers = semifinals.compactMap { match in
            [match.player1, match.player2].compactMap { $0 }.first { $0.id != match.winner?.id }
        }
        guard losers.count == 2 else { return }
        if var existing = cup.thirdPlaceMatch {
            existing.player1 = losers[0]
            existing.player2 = losers[1]
            cup.thirdPlaceMatch = existing
        } else {
            cup.thirdPlaceMatch = CupMatch(id: UUID(), round: cup.rounds.count, position: 0, player1: losers[0], player2: losers[1], winner: nil)
        }
        tournament = cup
    }

    private func reload() {
        guard let data = ICloudSync.shared.load(forKey: key), let saved = try? JSONDecoder().decode(CupTournament.self, from: data) else { return }
        tournament = saved
    }

    private func save() {
        guard persistent, let tournament, let data = try? JSONEncoder().encode(tournament) else { return }
        ICloudSync.shared.save(data, forKey: key)
    }
}

struct CupRootView: View {
    @ObservedObject private var store = CupTournamentStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var game: GameStore?
    @State private var confirmNewCup = false

    var body: some View {
        ScreenStack {
            Group {
                if let game {
                    GameView(cupDuel: true, store: game, pause: { game.pauseForNavigation(); self.game = nil }) { finish(game) }
                } else if let tournament = store.tournament {
                    CupBracketView(
                        tournament: tournament,
                        playNext: { game = store.gameForNextMatch() },
                        newCup: { confirmNewCup = true }
                    )
                } else {
                    CupSetupView()
                }
            }
            .sportsScreen()
            .navigationTitle(game == nil ? "Kup" : "Kup duel")
            .toolbar {
                if game == nil {
                    ToolbarItem(placement: .screenBack) { ScreenBack(fallback: "Gotovo") { dismiss() } }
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
    @State private var profileIDs = [UUID?](repeating: nil, count: 32)
    @State private var countText = "8"
    @State private var rosterPage = 0
    @State private var names = Array(repeating: "", count: 32)
    @State private var gameType: GameType = .fiveOhOne
    @State private var doubleOut = true
    @State private var legsToWin = 1
    @State private var setsToWin = 1

    private var count: Int? {
        guard let value = Int(countText), (2...32).contains(value) else { return nil }
        return value
    }
    private var enteredNames: [String] { (0..<(count ?? 0)).map { names[$0].trimmingCharacters(in: .whitespacesAndNewlines) } }
    private var valid: Bool { count != nil && enteredNames.allSatisfy { !$0.isEmpty } && Set(enteredNames.map { $0.lowercased() }).count == count }

    var body: some View {
        MatchForm(first: "FORMAT KUPA", second: "IGRAČI", stackInPortrait: false) {
            Section {
                ModeDescription("Napravi eliminacioni turnir za 2–32 igrača i prati napredovanje kroz kostur kupa.", icon: "trophy.fill")
            }
            Section("FORMAT KUPA") {
                HStack {
                    Text("Broj igrača")
                    Spacer()
                    TextField("2–32", text: $countText)
                        .multilineTextAlignment(.trailing)
                        .frame(width: desktopSize(72, mac: 135))
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: countText) { _, value in
                            countText = String(value.filter(\.isNumber).prefix(2))
                        }
                }
                if count == nil { Text("Upiši broj od 2 do 32.").font(.scoreNote).foregroundStyle(DartPalette.red) }
                Picker("Igra", selection: $gameType) { ForEach(GameType.allCases) { Text($0.title).tag($0) } }
                Toggle("Double out", isOn: $doubleOut)
                Picker("Legovi", selection: $legsToWin) { ForEach(1...3, id: \.self) { Text("Prvi do \($0)").tag($0) } }
                Picker("Setovi", selection: $setsToWin) { ForEach(1...3, id: \.self) { Text("Prvi do \($0)").tag($0) } }
            }
        } trailing: {
            Section("IGRAČI") {
                let total = count ?? 0
                let last = max(0, total - 1) / 4
                let start = isTablet ? min(last, rosterPage) * 4 : 0
                if isTablet && last > 0 {
                    Stepper(value: $rosterPage, in: 0...last) {
                        Text(verbatim: "\(start + 1)–\(min(start + 4, total)) / \(total)")
                            .font(.scoreHeading).monospacedDigit()
                    }
                }
                ForEach(start..<(isTablet ? min(start + 4, total) : total), id: \.self) { index in
                    ModeNameField(number: index + 1, name: $names[index], profileID: $profileIDs[index], used: Array(profileIDs.prefix(count ?? 0)))
                }
                if !profiles.profiles.isEmpty {
                    Text("Izaberi profil za ličnu statistiku. Ručni unos je gost.").font(.scoreNote).foregroundStyle(.secondary)
                }
            }
            Section {
                Button("Napravi kostur", systemImage: "trophy.fill") {
                    CupTournamentStore.shared.create(names: enteredNames, gameType: gameType, doubleOut: doubleOut, legsToWin: legsToWin, setsToWin: setsToWin, profiles: profileIDs)
                }
                .disabled(!valid)
            } footer: {
                Text(valid ? "Parovi se formiraju redosledom unosa; slobodna mesta automatski prolaze dalje." : "Sva imena moraju biti popunjena i jedinstvena.")
            }
        }
        .formStyle(.grouped)
        .onChange(of: count) { _, _ in rosterPage = 0 }
    }
}

private struct CupBracketView: View {
    private var cupSnapshot: ModeSnapshot {
        let matches = tournament.rounds.flatMap { $0 } + [tournament.thirdPlaceMatch].compactMap { $0 }
        let entrants = (tournament.rounds.first ?? []).flatMap { [$0.player1, $0.player2].compactMap { $0 } }
        return ModeSnapshot(.cup, entrants.map { ModePlayer(name: $0.name, profileID: $0.profileID) },
                            scores: entrants.map { p in matches.filter { $0.winner?.id == p.id }.count })
    }
    @Environment(\.horizontalSizeClass) private var widthClass
    let tournament: CupTournament
    let playNext: () -> Void
    let newCup: () -> Void

    var body: some View {
        ZStack {
            AppBackground()
            VStack(spacing: 16) {
                if usesFullScreens && !(isTablet && widthClass == .compact) {
                    HStack(spacing: 12) {
                        if let champion = tournament.champion {
                            Label("Šampion: \(champion.name)", systemImage: "trophy.fill")
                                .sportsScore(.largeTitle).frame(maxWidth: .infinity)
                        } else if let next = tournament.nextMatch {
                            Button("Igraj: \(next.player1?.name ?? "") – \(next.player2?.name ?? "")", systemImage: "play.fill", action: playNext)
                                .buttonStyle(BoardKeyStyle(height: 78, tint: DartPalette.darkGreen, size: 30))
                        }
                        Button("Novi kup", systemImage: "plus.circle", action: newCup)
                            .buttonStyle(BoardKeyStyle(height: 78, size: 22)).frame(maxWidth: 190)
                    }.padding(.horizontal, 20).padding(.top, 12)
                } else {
                    ViewThatFits {
                        HStack(spacing: 12) { bracketActions }
                        VStack(spacing: 10) { bracketActions }
                    }.padding(.top)
                }
                CupBracketDiagram(tournament: tournament)
            }
        }
        .modeStats(cupSnapshot)
        .hubFrame(HubFrame(mode: "Cup", names: [tournament.champion?.name ?? "Cup"], scores: [0],
            winner: tournament.champion == nil ? nil : 0,
            rounds: tournament.rounds.map { round in
                round.map { [$0.player1?.name ?? "—", $0.player2?.name ?? "—", $0.winner?.name ?? ""] }
            }))
    }

    @ViewBuilder
    private var bracketActions: some View {
        if let champion = tournament.champion {
            Label("Šampion: \(champion.name)", systemImage: "trophy.fill")
                .sportsScore(.title2)
        } else if let next = tournament.nextMatch {
            Button("Igraj: \(next.player1?.name ?? "") – \(next.player2?.name ?? "")", systemImage: "play.fill", action: playNext)
                .sportsButton(prominent: true).tint(DartPalette.red).controlSize(.large)
                .lineLimit(1).minimumScaleFactor(0.7)
        }
        Button("Novi kup", systemImage: "plus.circle", action: newCup)
            .sportsButton()
    }

    private func roundTitle(_ round: Int, total: Int) -> String {
        let remaining = total - round
        if remaining == 1 { return String(localized: "FINALE") }
        if remaining == 2 { return String(localized: "POLUFINALE") }
        if remaining == 3 { return String(localized: "ČETVRTFINALE") }
        return String(localized: "KOLO \(round + 1)")
    }
}

private struct CupBracketDiagram: View {
    let tournament: CupTournament
    private var cardWidth: CGFloat { usesFullScreens ? 286 : 210 }
    private var cardHeight: CGFloat { usesFullScreens ? 108 : 76 }
    private let columnGap: CGFloat = 86
    private let matchGap: CGFloat = 30
    private let headerHeight: CGFloat = 50
    private let padding: CGFloat = 24

    private var firstRoundCount: Int { max(1, tournament.rounds.first?.count ?? 1) }
    private var columnStep: CGFloat { cardWidth + columnGap }
    private var rowStep: CGFloat { cardHeight + matchGap }
    private var bracketHeight: CGFloat { headerHeight + CGFloat(firstRoundCount) * rowStep }
    private var participantCount: Int { tournament.rounds.first?.flatMap { [$0.player1, $0.player2].compactMap { $0 } }.count ?? 0 }
    private var hasThirdPlace: Bool { participantCount >= 4 }
    private var contentHeight: CGFloat { bracketHeight + (hasThirdPlace ? cardHeight + 86 : 0) + padding * 2 }
    private var contentWidth: CGFloat { padding * 2 + CGFloat(tournament.rounds.count) * cardWidth + CGFloat(max(0, tournament.rounds.count - 1)) * columnGap }

    @State private var selectedRound = 0

    var body: some View {
        if isTablet && !tournament.rounds.isEmpty {
            let round = min(selectedRound, tournament.rounds.count - 1)
            let matches = tournament.rounds[round]
            VStack {
                Picker("Kup", selection: $selectedRound) {
                    ForEach(tournament.rounds.indices, id: \.self) { index in
                        Text(roundTitle(index)).tag(index)
                    }
                }.pickerStyle(.menu).font(.scoreHeading).frame(minHeight: 48)
                MatchPages(count: matches.count, rowHeight: 128) { range in
                    ScrollView {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 16)], spacing: 16) {
                            ForEach(matches[range]) { match in
                                CupMatchCard(match: match, active: match.id == tournament.activeMatchID)
                                    .frame(minHeight: cardHeight)
                            }
                            if round == tournament.rounds.count - 1 && hasThirdPlace {
                                VStack {
                                    Text("3. MESTO").font(.scoreHeading)
                                    if let third = tournament.thirdPlaceMatch {
                                        CupMatchCard(match: third, active: third.id == tournament.activeMatchID)
                                            .frame(minHeight: cardHeight)
                                    } else { CupEmptyMatchCard().frame(minHeight: cardHeight) }
                                }
                            }
                        }.padding()
                    }
                }.id(round)
            }
        } else {
            diagram
        }
    }

    private var diagram: some View {
        ScrollView([.horizontal, .vertical]) {
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in drawConnectors(context: &context) }

                ForEach(tournament.rounds.indices, id: \.self) { round in
                    Text(roundTitle(round))
                        .font(usesFullScreens ? .title2.bold() : .headline.bold())
                        .foregroundStyle(.secondary)
                        .frame(width: cardWidth)
                        .position(x: x(round) + cardWidth / 2, y: padding + 14)

                    ForEach(tournament.rounds[round]) { match in
                        CupMatchCard(match: match, active: match.id == tournament.activeMatchID)
                            .frame(width: cardWidth, height: cardHeight)
                            .position(x: x(round) + cardWidth / 2, y: center(round: round, position: match.position))
                    }
                }

                if hasThirdPlace {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("3. MESTO").font(.headline.bold()).foregroundStyle(.secondary)
                        if let third = tournament.thirdPlaceMatch {
                            CupMatchCard(match: third, active: third.id == tournament.activeMatchID)
                                .frame(width: cardWidth, height: cardHeight)
                        } else {
                            CupEmptyMatchCard()
                                .frame(width: cardWidth, height: cardHeight)
                        }
                    }
                    .position(x: x(tournament.rounds.count - 1) + cardWidth / 2, y: bracketHeight + cardHeight / 2 + 44)
                }
            }
            .frame(width: contentWidth, height: contentHeight)
        }
    }

    private func x(_ round: Int) -> CGFloat { padding + CGFloat(round) * columnStep }

    private func center(round: Int, position: Int) -> CGFloat {
        let factor = CGFloat(1 << round)
        let slot = (CGFloat(2 * position + 1) * factor - 1) / 2
        return padding + headerHeight + cardHeight / 2 + slot * rowStep
    }

    private func roundTitle(_ round: Int) -> String {
        let remaining = tournament.rounds.count - round
        if remaining == 1 { return String(localized: "FINALE") }
        if remaining == 2 { return String(localized: "1/2 FINALE") }
        if remaining == 3 { return String(localized: "1/4 FINALE") }
        if remaining == 4 { return String(localized: "1/8 FINALA") }
        if remaining == 5 { return String(localized: "1/16 FINALA") }
        return String(localized: "KOLO \(round + 1)")
    }

    private func drawConnectors(context: inout GraphicsContext) {
        for round in tournament.rounds.indices.dropLast() {
            for match in tournament.rounds[round] {
                let start = CGPoint(x: x(round) + cardWidth, y: center(round: round, position: match.position))
                let end = CGPoint(x: x(round + 1), y: center(round: round + 1, position: match.position / 2))
                let elbowX = start.x + columnGap / 2
                var path = Path()
                path.move(to: start)
                path.addLine(to: CGPoint(x: elbowX, y: start.y))
                path.addLine(to: CGPoint(x: elbowX, y: end.y))
                path.addLine(to: end)
                context.stroke(path, with: .color(.secondary.opacity(0.7)), lineWidth: 1.5)
            }
        }
    }
}

private struct CupEmptyMatchCard: View {
    var body: some View {
        VStack(spacing: 0) {
            row
            Divider()
            row
        }
        .background(Color.white.opacity(0.045), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.12)))
    }

    private var row: some View {
        HStack {
            Text("Čeka polufinale").lineLimit(1)
            Spacer()
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(10)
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
        .background(active ? DartPalette.cream.opacity(0.16) : DartPalette.offWhite.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(active ? DartPalette.gold : DartPalette.offWhite.opacity(0.12)))
    }

    private func row(_ player: CupParticipant?) -> some View {
        HStack {
            Text(player?.name ?? "—").lineLimit(1)
            Spacer()
            if player?.id == match.winner?.id { Image(systemName: "checkmark.circle.fill").foregroundStyle(DartPalette.green) }
        }
        .font((usesFullScreens ? Font.title2 : .subheadline).weight(player?.id == match.winner?.id ? .bold : .regular))
        .padding(10)
    }
}

extension CupTournament {
    func standings() -> ModeResult? {
        guard let champion, let opening = rounds.first else { return nil }
        let players = opening.flatMap { [$0.player1, $0.player2].compactMap { $0 } }
        var places = [champion.id: 1]
        for round in rounds {
            for match in round {
                guard let a = match.player1, let b = match.player2, let winner = match.winner else { continue }
                places[winner.id == a.id ? b.id : a.id] = round.count + 1
            }
        }
        if let bronze = thirdPlaceMatch, let a = bronze.player1, let b = bronze.player2, let winner = bronze.winner {
            places[winner.id] = 3
            places[winner.id == a.id ? b.id : a.id] = 4
        }
        let rows = players.map { player in
            ModePlayer(name: player.name, profileID: player.profileID, won: player.id == champion.id, placement: places[player.id])
        }
        return ModeResult(id: id, mode: .cup, players: rows.sorted { ($0.placement ?? 99) < ($1.placement ?? 99) }, tournamentID: id)
    }
}
