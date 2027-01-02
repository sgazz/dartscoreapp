import SwiftUI

struct LiveRow {
    let name: String
    let profile: UUID?
    let metrics: [(String, String)]
    var fields: [Int: TargetCount] = [:]
    var intended: [Int: TargetCount] = [:]
}

protocol GameModeStatisticsProvider {
    var mode: MatchMode { get }
    var rows: [LiveRow] { get }
}

struct ModeSnapshot: GameModeStatisticsProvider {
    let mode: MatchMode
    let rows: [LiveRow]

    init(_ mode: MatchMode, _ players: [ModePlayer], scores: [Int]) {
        self.mode = mode
        rows = zip(players, scores).map { p, score in
            var values: [(String, String)] = []
            switch mode {
            case .highscore:
                let average = p.rounds.isEmpty ? "—" : ModeSummary.number(Double(p.rounds.reduce(0,+)) / Double(p.rounds.count))
                values = [("Prosek runde", average), ("Najbolja runda", p.rounds.max().map(String.init) ?? "—"), ("Runde", String(p.rounds.count))]
            case .cricket:
                values = [("MPR", p.darts == 0 ? "—" : ModeSummary.number(p.mpr)), ("Zatvorena polja", String(p.closedFields ?? 0)), ("Oznake", String(p.marks))]
            case .killer:
                values = [("Eliminacije", String(p.eliminations)), ("Izgubljeni životi", String(p.livesLost)), ("Uspešnost napada", ModeSummary.rate(p.attackHits ?? 0, p.attacks ?? 0))]
            case .shanghai:
                values = [("Single", String(p.singles)), ("Double", String(p.doubles)), ("Triple", String(p.triples))]
            case .around, .bobs:
                values = [("Pogoci", String(p.hits))]
            case .cup:
                values = [("Dobijeni dueli", String(score))]
            case .checkout, .duel: break
            }
            if mode != .cup {
                let label = mode == .killer ? "Životi" : mode == .around ? "Cilj" : "Rezultat"
                values.insert((label, String(score)), at: 0)
            }
            if mode != .highscore && mode != .cup {
                values += [("Strelice", String(p.darts)), ("Preciznost", ModeSummary.rate(p.hits, p.darts))]
            }
            return LiveRow(name: p.name, profile: p.profileID, metrics: values, fields: p.fields, intended: p.intended ?? [:])
        }
    }
}

extension View {
    func modeStats(_ provider: some GameModeStatisticsProvider) -> some View {
        toolbar {
            ToolbarItem(placement: .primaryAction) {
                StatisticsLink(mode: provider.mode, rows: provider.rows)
            }
        }
    }
}

struct StatisticsLink: View {
    let mode: MatchMode?
    let rows: [LiveRow]
    @State private var open = false
    var body: some View {
        Button("Statistika", systemImage: "chart.bar.fill") { open = true }
            .help("Statistika")
            .appScreen(isPresented: $open) {
                GameStatistics(mode: mode, rows: rows)
            }
    }
}

private struct GameStatistics: View {
    let mode: MatchMode?
    let rows: [LiveRow]
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var profiles = PlayerProfileStore.shared
    @Environment(\.horizontalSizeClass) private var widthClass
    @State private var tab = 0
    @State private var selected: UUID?
    private var profile: PlayerProfile? {
        let id = selected ?? rows.compactMap(\.profile).first
        return profiles.profiles.first { $0.id == id } ?? profiles.profiles.first
    }
    var body: some View {
        ScreenStack {
            VStack(spacing: 12) {
                Picker("Statistika", selection: $tab) {
                    Text("Uživo").tag(0)
                    Text("Istorija").tag(1)
                    Text("Karijera").tag(2)
                }.matchPicker().padding(.horizontal)
                if tab == 0 {
                    MatchPages(count: rows.count, rowHeight: widthClass == .regular ? 215 : 410) { range in
                        ScrollView {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: usesFullScreens ? 310 : 245))], spacing: 14) {
                                ForEach(range, id: \.self) { i in
                                    let row = rows[i]
                                    VStack(spacing: 10) {
                                        Text(row.name).font(.title.bold()).foregroundStyle(DartPalette.green)
                                        ForEach(row.metrics.indices, id: \.self) { j in
                                            let item = row.metrics[j]
                                            HStack {
                                                Text(LocalizedStringKey(item.0)).font(.scoreBody)
                                                Spacer()
                                                Text(verbatim: item.1).monospacedDigit()
                                                    .font(.system(size: usesFullScreens ? 38 : 25, weight: .heavy, design: .rounded))
                                                    .lineLimit(1).minimumScaleFactor(0.55)
                                            }
                                        }
                                        if let mode, !row.fields.isEmpty || !row.intended.isEmpty {
                                            DisclosureGroup("Mapa pogodaka") {
                                                if !row.fields.isEmpty { TargetGrid(mode: mode, fields: row.fields) }
                                                if !row.intended.isEmpty { TargetGrid(mode: mode, fields: row.intended, intended: true) }
                                            }
                                        }
                                    }.padding().sportsSurface(radius: 18)
                                }
                            }.padding()
                        }
                    }
                } else if tab == 1 {
                    if let mode { ModeHistory(mode: mode) }
                    else { X01Results() }
                } else if let profile {
                    Picker("Igrač", selection: Binding(get: { profile.id }, set: { selected = $0 })) {
                        ForEach(profiles.profiles) { Text($0.name).tag($0.id) }
                    }.pickerStyle(.menu)
                    if let mode {
                        ScrollView { ModeDashboard(mode: mode, profile: profile).padding() }
                    } else {
                        PlayerStatisticsView(profile: profile)
                    }
                } else {
                    ContentUnavailableView("Nema profila", systemImage: "person.crop.circle")
                }
                Spacer(minLength: 0)
            }.sportsScreen(library: true)
            .navigationTitle(mode?.title ?? "X01")
            .toolbar {
                ToolbarItem(placement: .screenBack) { ScreenBack { dismiss() } }
            }
        }
    }
}

private struct X01Results: View {
    @ObservedObject private var history = MatchHistoryStore.shared
    var body: some View {
        List(history.matches) { match in
            VStack(alignment: .leading) {
                Text(match.playedAt, style: .date).foregroundStyle(.secondary)
                ForEach(match.players) { player in
                    HStack {
                        Text(player.name)
                        Spacer()
                        Text("\(player.legs) · AVG \(ModeSummary.number(player.average))")
                    }
                }
            }
        }.overlay {
            if history.matches.isEmpty { ContentUnavailableView("Još nema rezultata", systemImage: "clock") }
        }
    }
}
