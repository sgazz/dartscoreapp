import SwiftUI
import Charts

private enum StatisticsPeriod: String, CaseIterable, Identifiable {
    case all = "Sve"
    case month = "Mesec"
    case year = "Godina"
    case lastTen = "Poslednjih 10"
    var id: String { rawValue }
}

private struct PlayerMatchEntry: Identifiable {
    let match: MatchRecord
    let player: MatchPlayerResult
    var id: UUID { match.id }
    var won: Bool { match.effectiveStatus == .completed && match.winnerName.caseInsensitiveCompare(player.name) == .orderedSame }
}

struct PlayerStatisticsSummary {
    let matches: Int
    let wins: Int
    let average: Double
    let checkout: Double
}

extension MatchHistoryStore {
    func statisticsSummary(for profile: PlayerProfile) -> PlayerStatisticsSummary {
        let entries = playerEntries(for: profile)
        let completed = entries.filter { $0.match.effectiveStatus == .completed }
        let wins = completed.filter(\.won).count
        let average = completed.isEmpty ? 0 : completed.reduce(0) { $0 + $1.player.average } / Double(completed.count)
        let checkoutValues = completed.compactMap { $0.player.checkoutPercentage }
        let checkout = checkoutValues.isEmpty ? 0 : checkoutValues.reduce(0, +) / Double(checkoutValues.count)
        return PlayerStatisticsSummary(matches: completed.count, wins: wins, average: average, checkout: checkout)
    }

    fileprivate func playerEntries(for profile: PlayerProfile) -> [PlayerMatchEntry] {
        matches.compactMap { match in
            guard let player = match.players.first(where: {
                $0.profileID == profile.id || ($0.profileID == nil && $0.name.caseInsensitiveCompare(profile.name) == .orderedSame)
            }) else { return nil }
            return PlayerMatchEntry(match: match, player: player)
        }
    }
}

struct PlayerStatisticsView: View {
    let profile: PlayerProfile
    @ObservedObject private var history = MatchHistoryStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var period: StatisticsPeriod = .all
    @State private var gameScore = 0

    private var entries: [PlayerMatchEntry] {
        var result = history.playerEntries(for: profile)
        if gameScore != 0 { result = result.filter { $0.match.gameScore == gameScore } }
        switch period {
        case .all: break
        case .month:
            let date = Calendar.current.date(byAdding: .month, value: -1, to: Date()) ?? .distantPast
            result = result.filter { $0.match.playedAt >= date }
        case .year:
            let date = Calendar.current.date(byAdding: .year, value: -1, to: Date()) ?? .distantPast
            result = result.filter { $0.match.playedAt >= date }
        case .lastTen: result = Array(result.prefix(10))
        }
        return result.sorted { $0.match.playedAt < $1.match.playedAt }
    }

    private var completed: [PlayerMatchEntry] { entries.filter { $0.match.effectiveStatus == .completed } }
    private var wins: Int { completed.filter(\.won).count }
    private var losses: Int { max(0, completed.count - wins) }
    private var average: Double { completed.isEmpty ? 0 : completed.reduce(0) { $0 + $1.player.average } / Double(completed.count) }
    private var firstNine: Double {
        let values = completed.compactMap { $0.player.firstNineAverage }
        return values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }
    private var checkout: Double {
        let values = completed.compactMap { $0.player.checkoutPercentage }
        return values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    profileHeader
                    filters
                    if entries.isEmpty {
                        ContentUnavailableView("Nema statistike", systemImage: "chart.xyaxis.line", description: Text("Odigrane partije ovog profila pojaviće se ovde."))
                            .frame(minHeight: 320)
                    } else {
                        metrics
                        outcomeChart
                        formChart
                        scoringChart
                        matchList
                    }
                }
                .padding()
            }
            .background(AppBackground())
            .navigationTitle("Statistika")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Gotovo") { dismiss() } } }
        }
        .frame(idealWidth: 900, idealHeight: 760)
    }

    private var profileHeader: some View {
        HStack(spacing: 14) {
            ProfileAvatarView(profile: profile, size: 68)
            VStack(alignment: .leading) {
                Text(profile.name).font(.title.bold())
                Text("Lični pregled rezultata").foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private var filters: some View {
        VStack(spacing: 10) {
            Picker("Period", selection: $period) {
                ForEach(StatisticsPeriod.allCases) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.segmented)
            Picker("Igra", selection: $gameScore) {
                Text("Sve igre").tag(0)
                Text("301").tag(301); Text("501").tag(501); Text("701").tag(701)
            }.pickerStyle(.segmented)
        }
        .padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }

    private var metrics: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 10)], spacing: 10) {
            metric("MEČEVI", "\(completed.count)", "sportscourt")
            metric("POBEDE", "\(wins)", "trophy.fill")
            metric("WIN RATE", (completed.isEmpty ? 0 : Double(wins) / Double(completed.count)).formatted(.percent.precision(.fractionLength(0))), "percent")
            metric("PROSEK", String(format: "%.1f", average), "chart.line.uptrend.xyaxis")
            metric("FIRST 9", String(format: "%.1f", firstNine), "9.circle")
            metric("CHECKOUT", checkout.formatted(.percent.scale(1).precision(.fractionLength(0))), "scope")
        }
    }

    private func metric(_ title: LocalizedStringKey, _ value: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.caption2.bold()).foregroundStyle(.secondary)
            Text(value).font(.title.bold()).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding()
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 15))
    }

    private var outcomeChart: some View {
        chartCard("POBEDE I PORAZI") {
            Chart {
                SectorMark(angle: .value("Mečevi", wins), innerRadius: .ratio(0.58), angularInset: 2)
                    .foregroundStyle(DartPalette.green).cornerRadius(4)
                SectorMark(angle: .value("Mečevi", losses), innerRadius: .ratio(0.58), angularInset: 2)
                    .foregroundStyle(DartPalette.red).cornerRadius(4)
            }
            .chartBackground { _ in
                VStack { Text("\(completed.count)").font(.title.bold()); Text("MEČEVA").font(.caption2).foregroundStyle(.secondary) }
            }
            .frame(height: 210)
            HStack { Label("Pobede \(wins)", systemImage: "circle.fill").foregroundStyle(DartPalette.green); Label("Porazi \(losses)", systemImage: "circle.fill").foregroundStyle(DartPalette.red) }.font(.caption)
        }
    }

    private var formChart: some View {
        chartCard("FORMA — PROSEK PO MEČU") {
            Chart(completed) { entry in
                LineMark(x: .value("Datum", entry.match.playedAt), y: .value("Prosek", entry.player.average))
                    .foregroundStyle(DartPalette.red).interpolationMethod(.catmullRom)
                PointMark(x: .value("Datum", entry.match.playedAt), y: .value("Prosek", entry.player.average))
                    .foregroundStyle(DartPalette.cream)
            }
            .chartYScale(domain: 0...max(100, (completed.map { $0.player.average }.max() ?? 0) + 10))
            .frame(height: 220)
        }
    }

    private var scoringChart: some View {
        let values = [
            ("100+", completed.reduce(0) { $0 + ($1.player.tonPlus ?? 0) }),
            ("140+", completed.reduce(0) { $0 + ($1.player.tonFortyPlus ?? 0) }),
            ("180", completed.reduce(0) { $0 + ($1.player.maximums ?? 0) })
        ]
        return chartCard("SCORING") {
            Chart(values, id: \.0) { item in
                BarMark(x: .value("Kategorija", item.0), y: .value("Broj", item.1))
                    .foregroundStyle(by: .value("Kategorija", item.0)).cornerRadius(6)
            }.frame(height: 210)
        }
    }

    private var matchList: some View {
        chartCard("ISTORIJA PROFILA") {
            ForEach(entries.reversed()) { entry in
                HStack {
                    Image(systemName: entry.match.effectiveStatus == .abandoned ? "pause.circle.fill" : (entry.won ? "checkmark.circle.fill" : "xmark.circle.fill"))
                        .foregroundStyle(entry.match.effectiveStatus == .abandoned ? DartPalette.gold : (entry.won ? DartPalette.green : DartPalette.red))
                    VStack(alignment: .leading) {
                        Text("\(entry.match.gameScore) · \(entry.won ? "Pobeda" : entry.match.effectiveStatus == .abandoned ? "Prekinuto" : "Poraz")").fontWeight(.semibold)
                        Text(entry.match.playedAt, format: .dateTime.day().month().year()).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("AVG \(entry.player.average, specifier: "%.1f")").monospacedDigit()
                }
                if entry.id != entries.first?.id { Divider() }
            }
        }
    }

    private func chartCard<Content: View>(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.caption.bold()).foregroundStyle(.secondary)
            content()
        }
        .padding().frame(maxWidth: .infinity, alignment: .leading)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 18))
    }
}
