import SwiftUI
import Charts

private enum StatisticsPeriod: String, CaseIterable, Identifiable {
    case all = "Sve"
    case month = "Mesec"
    case year = "Godina"
    case lastTen = "Poslednjih 10"
    var id: String { rawValue }
}

private func decimal(_ value: Double?) -> String {
    value?.formatted(.number.precision(.fractionLength(1))) ?? "—"
}

private func integer(_ value: Int?) -> String { value?.formatted() ?? "—" }

private func ratio(_ count: Int, _ total: Int) -> String {
    guard total > 0 else { return "—" }
    return (Double(count) / Double(total)).formatted(.percent.precision(.fractionLength(1)))
}

private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
    VStack(alignment: .leading, spacing: 12) {
        Text(LocalizedStringKey(title)).font(.scoreHeading).accessibilityAddTraits(.isHeader)
        content()
    }
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .sportsSurface()
}

private func metric(_ title: String, _ value: String, _ symbol: String, positive: Bool = false) -> some View {
    VStack(alignment: .leading, spacing: 8) {
        Label {
            Text(LocalizedStringKey(title)).foregroundStyle(.secondary)
        } icon: {
            Image(systemName: symbol).foregroundStyle(positive ? DartPalette.green : .secondary)
        }.font(.scoreNote.weight(.semibold))
        Text(value).sportsScore(.title2)
    }
    .padding(14)
    .frame(maxWidth: .infinity, alignment: .leading)
    .sportsSurface(radius: 16)
    .accessibilityElement(children: .combine)
}

struct BoardAnalytics: View {
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var type
    let hits: [Int: Int]
    @State private var selected = 20
    @State private var distributionPage = false

    private var segments: [Int] { Array(1...20) + [25] }

    private func count(_ segment: Int, _ multiplier: DartMultiplier) -> Int {
        hits[MatchAnalytics.hitKey(segment: segment, multiplier: multiplier.rawValue), default: 0]
    }

    private func total(_ segment: Int) -> Int {
        DartMultiplier.allCases.reduce(0) { $0 + count(segment, $1) }
    }

    private var map: some View {
        let peak = max(1, hits.filter { $0.key / 4 > 0 }.values.max() ?? 1)
        return GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                Image("DartBoard").resizable().scaledToFit().brightness(-0.30)
                Canvas { context, size in
                    let rect = CGRect(origin: .zero, size: size)
                    for segment in segments {
                        for multiplier in DartMultiplier.allCases where segment != 25 || multiplier != .triple {
                            let target = CheckoutTarget(segment: segment, multiplier: multiplier, label: "")
                            let path = CheckoutMask(targets: [target]).path(in: rect)
                            let value = count(segment, multiplier)
                            if value > 0 {
                                context.fill(path, with: .color(DartPalette.green.opacity(0.17 + 0.60 * Double(value) / Double(peak))))
                            }
                            if segment == selected {
                                context.stroke(path, with: .color(.white.opacity(0.75)), lineWidth: 1)
                            }
                        }
                    }
                }
            }
            .frame(width: side, height: side)
            .contentShape(Circle())
            .gesture(SpatialTapGesture().onEnded { event in
                guard side > 0 else { return }
                let hit = DartboardGeometry.hit(at: event.location, in: side)
                if hit.segment != 0 { selected = hit.segment }
            })
            .accessibilityHidden(true)
            .frame(maxWidth: .infinity)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 410)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var segmentInfo: some View {
        Picker("Segment", selection: $selected) {
            ForEach(segments, id: \.self) { Text($0 == 25 ? "Bull" : "\($0)").tag($0) }
        }.pickerStyle(.menu)
        ForEach(DartMultiplier.allCases.filter { selected != 25 || $0 != .triple }) { multiplier in
            let label = selected == 25 ? (multiplier == .double ? "Inner bull" : "Outer bull") : multiplier.title
            LabeledContent(label, value: integer(count(selected, multiplier)))
        }
        let rawPoints = DartMultiplier.allCases.reduce(0) { $0 + count(selected, $1) * selected * $1.rawValue }
        LabeledContent("Segment face-value points", value: integer(rawPoints))
        Text("Brighter beds have more recorded hits. Counts include bust darts; face-value points are not the credited match score.")
            .font(.scoreNote).foregroundStyle(.secondary)
    }

    var body: some View {
        if hits.isEmpty {
            ContentUnavailableView("No individual darts recorded", systemImage: "scope",
                                   description: Text("Use dart-by-dart or board input. Visit totals cannot identify hit segments."))
        } else {
            let distribution = [
                ("Single", (1...20).reduce(0) { $0 + count($1, .single) }),
                ("Double", (1...20).reduce(0) { $0 + count($1, .double) }),
                ("Triple", (1...20).reduce(0) { $0 + count($1, .triple) }),
                ("Bull", total(25)), ("Miss", total(0))
            ]
            if isTablet {
                Picker("Dartboard", selection: $distributionPage) {
                    Text("Hit map").tag(false)
                    Text("Hit distribution").tag(true)
                }.matchPicker()
            }
            if !isTablet || !distributionPage {
                card("Hit map") {
                    if isTablet && width == .regular && !type.isAccessibilitySize {
                        HStack(spacing: 16) {
                            map.frame(maxWidth: 235)
                            VStack(alignment: .leading, spacing: 10) { segmentInfo }
                        }
                    } else {
                        map
                        segmentInfo
                    }
                }
            }
            if !isTablet || distributionPage {
                card("Hit distribution") {
                    Chart(distribution, id: \.0) { item in
                        BarMark(x: .value("Hits", item.1), y: .value("Bed", item.0))
                            .foregroundStyle(item.0 == "Miss" ? DartPalette.red : DartPalette.green)
                            .annotation(position: .trailing) { Text(item.1.formatted()).font(.scoreDetail) }
                    }.frame(height: 185)
                    if let frequent = segments.filter({ total($0) > 0 }).max(by: { total($0) < total($1) }) {
                        LabeledContent("Most-hit segment", value: frequent == 25 ? "Bull" : "\(frequent)")
                    }
                    LabeledContent("Recorded miss rate", value: ratio(total(0), hits.values.reduce(0, +)))
                    Text("Hit counts show where darts landed. They cannot establish accuracy without the intended target.")
                        .font(.scoreNote).foregroundStyle(.secondary)
                }
            }
        }
    }
}

private struct AnalyticsTotals {
    var matches = 0
    var detailedMatches = 0
    var darts = 0
    var weightedAverage = 0.0
    var firstPoints = 0
    var firstDarts = 0
    var bestVisit: Int?
    var highestCheckout: Int?
    var bestLeg: Int?
    var wonLegs = 0
    var legDarts = 0
    var visits = 0
    var points = 0
    var squares = 0
    var sixty = 0
    var scoringRecords = 0
    var hundreds = 0
    var oneForties = 0
    var maximums = 0
    var hits: [Int: Int] = [:]
    var checkouts: [Int: CheckoutSample] = [:]
    var doubles: [Int: CheckoutSample] = [:]

    var average: Double? { darts > 0 ? weightedAverage / Double(darts) : nil }
    var firstNine: Double? { firstDarts > 0 ? 3 * Double(firstPoints) / Double(firstDarts) : nil }
    var consistency: Double? {
        guard visits > 1 else { return nil }
        let mean = Double(points) / Double(visits)
        return sqrt(max(0, Double(squares) / Double(visits) - mean * mean))
    }

    mutating func add(_ player: MatchPlayerResult) {
        matches += 1
        darts += player.dartsThrown
        weightedAverage += player.average * Double(player.dartsThrown)
        if player.dartsThrown > 0 { bestVisit = max(bestVisit ?? 0, player.bestVisit) }
        if let finish = player.highestCheckout, finish > 0 { highestCheckout = max(highestCheckout ?? 0, finish) }
        if let ton = player.tonPlus, let high = player.tonFortyPlus, let maxVisit = player.maximums {
            scoringRecords += 1
            hundreds += ton + high + maxVisit
            oneForties += high + maxVisit
            maximums += maxVisit
        }
        guard let data = player.analytics else { return }
        detailedMatches += 1
        firstPoints += data.firstNinePoints
        firstDarts += data.firstNineDarts
        if let leg = data.bestLeg { bestLeg = min(bestLeg ?? leg, leg) }
        wonLegs += data.wonLegs
        legDarts += data.wonLegDarts
        visits += data.visits
        points += data.points
        squares += data.squaredVisitPoints
        sixty += data.visits60
        hits.merge(data.hits, uniquingKeysWith: +)
        checkouts.merge(data.checkoutVisits, uniquingKeysWith: Self.combine)
        doubles.merge(data.doubleOpportunities, uniquingKeysWith: Self.combine)
    }

    nonisolated static func combine(_ a: CheckoutSample, _ b: CheckoutSample) -> CheckoutSample {
        CheckoutSample(opportunities: a.opportunities + b.opportunities, finishes: a.finishes + b.finishes)
    }
}

struct PlayerStatisticsView: View {
    @State private var selectedMode: MatchMode?
    let profile: PlayerProfile
    @ObservedObject private var history = MatchHistoryStore.shared
    @ObservedObject private var profiles = PlayerProfileStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var period: StatisticsPeriod = .all
    @State private var gameScore = 0
    @State private var status: MatchStatus? = nil
    @State private var opponent: String? = nil
    @State private var selectedProfileID: UUID? = nil
    @State private var selectedDate: Date?
    @State private var section = DashboardSection.overview
    @State private var overviewPage = 0
    @State private var checkoutPage = 0
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var type
    @State private var editingFilters = false

    private enum DashboardSection: String, CaseIterable {
        case overview = "Overview", board = "Dartboard", checkout = "Checkout", matches = "Matches"
    }

    private struct Opponent: Identifiable {
        let id: String
        let name: String
    }

    private func identity(_ player: MatchPlayerResult) -> String {
        player.profileID?.uuidString ?? player.name.lowercased()
    }

    private func rivals(in entry: PlayerMatchEntry) -> [MatchPlayerResult] {
        entry.match.players.filter { $0.id != entry.player.id }
    }

    var body: some View {
        let selectedProfile = profiles.profiles.first { $0.id == selectedProfileID } ?? profile
        let all = history.playerEntries(for: selectedProfile)
        let opponents = Dictionary(all.flatMap(rivals).map { (identity($0), $0.name) }, uniquingKeysWith: { first, _ in first })
            .map { Opponent(id: $0.key, name: $0.value) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let entries = filtered(all)
        let totals = entries.reduce(into: AnalyticsTotals()) { $0.add($1.player) }
        ScreenStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: isTablet ? 10 : 18) {
                    if isTablet && width == .regular && !type.isAccessibilitySize {
                        HStack(spacing: 16) { playerHeader(selectedProfile) }
                    } else {
                        playerHeader(selectedProfile)
                    }
                    if let selectedMode {
                        ModeDashboard(mode: selectedMode, profile: selectedProfile)
                    } else {
                        if isTablet {
                            DisclosureGroup("Filters", isExpanded: $editingFilters) {
                                filters(opponents)
                            }
                        } else { filters(opponents) }
                        Picker("Dashboard", selection: $section) {
                            ForEach(DashboardSection.allCases, id: \.self) { Text(LocalizedStringKey($0.rawValue)).tag($0) }
                        }
                        .matchPicker()
                        .tint(DartPalette.green)
                        if isTablet && editingFilters {
                            Button("Gotovo") { editingFilters = false }.sportsButton(prominent: true)
                        } else if entries.isEmpty {
                            ContentUnavailableView("No matching games", systemImage: "chart.xyaxis.line",
                                                   description: Text("Play an X01 match or change the filters."))
                        } else {
                            Text("Detailed tracking available for \(totals.detailedMatches) of \(totals.matches) matches. A dash means no measured data.")
                                .font(.scoreNote).foregroundStyle(.secondary)
                            switch section {
                            case .overview: overview(entries, totals, playerName: selectedProfile.name)
                            case .board: BoardAnalytics(hits: totals.hits)
                            case .checkout: checkout(totals)
                            case .matches: matchHistory(entries)
                            }
                        }
                    }
                }
                .padding(20)
                .frame(maxWidth: desktopSize(1080, mac: 1180))
                .frame(maxWidth: .infinity)
            }
            .background(AppBackground(library: true))
            .navigationTitle("Statistics")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { ToolbarItem(placement: .screenBack) { ScreenBack(fallback: "Done") { dismiss() } } }
        }
        .frame(idealWidth: 940, idealHeight: 780)
        .onChange(of: selectedProfileID) { _, _ in
            opponent = nil
            selectedDate = nil
        }
        .onChange(of: period) { _, _ in selectedDate = nil }
        .onChange(of: gameScore) { _, _ in selectedDate = nil }
        .onChange(of: status) { _, _ in selectedDate = nil }
        .onChange(of: opponent) { _, _ in selectedDate = nil; overviewPage = 0 }
    }

    @ViewBuilder private func playerHeader(_ selectedProfile: PlayerProfile) -> some View {
        HStack(spacing: 16) {
            ProfileAvatarView(profile: selectedProfile, size: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(selectedProfile.name).font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                Label(selectedMode?.title ?? String(localized: "X01 performance"), systemImage: selectedMode?.icon ?? "chart.xyaxis.line")
                    .foregroundStyle(DartPalette.green)
                    .font(.scoreBody.weight(.semibold))
            }
        }
        ModePicker(selection: $selectedMode)
    }

    private func filtered(_ all: [PlayerMatchEntry]) -> [PlayerMatchEntry] {
        let calendar = Calendar.current
        let cutoff: Date = switch period {
        case .month: calendar.date(byAdding: .month, value: -1, to: .now) ?? .distantPast
        case .year: calendar.date(byAdding: .year, value: -1, to: .now) ?? .distantPast
        default: .distantPast
        }
        let result = all.filter { entry in
            entry.match.playedAt >= cutoff &&
                (gameScore == 0 || entry.match.gameScore == gameScore) &&
                (status == nil || entry.match.effectiveStatus == status) &&
                (opponent == nil || rivals(in: entry).contains { identity($0) == opponent })
        }
        return period == .lastTen ? Array(result.prefix(10)) : result
    }

    private func filters(_ opponents: [Opponent]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: desktopSize(150, mac: 190)))], alignment: .leading, spacing: 10) {
            if profiles.profiles.contains(where: { $0.id != profile.id }) {
                Picker("Player", selection: $selectedProfileID) {
                    Text(profile.name).tag(nil as UUID?)
                    ForEach(profiles.profiles.filter { $0.id != profile.id }) {
                        Text($0.name).tag(Optional($0.id))
                    }
                }
            }
            filterLabel("Date range") {
                Picker("Date range", selection: $period) {
                Text("All time").tag(StatisticsPeriod.all)
                Text("Past month").tag(StatisticsPeriod.month)
                Text("Past year").tag(StatisticsPeriod.year)
                Text("Last 10 matches").tag(StatisticsPeriod.lastTen)
                }
            }
            filterLabel("Game mode") {
                Picker("Game mode", selection: $gameScore) {
                Text("All X01").tag(0)
                ForEach(GameType.allCases) { Text($0.title).tag($0.rawValue) }
                }
            }
            filterLabel("Match status") {
                Picker("Match status", selection: $status) {
                Text("All matches").tag(nil as MatchStatus?)
                Text("Completed").tag(MatchStatus.completed as MatchStatus?)
                Text("Abandoned").tag(MatchStatus.abandoned as MatchStatus?)
                }
            }
            filterLabel("Opponent") {
                Picker("Opponent", selection: $opponent) {
                Text("All opponents").tag(nil as String?)
                ForEach(opponents) { Text($0.name).tag(Optional($0.id)) }
                }
            }
        }
        .pickerStyle(.menu)
        .padding().sportsSurface()
    }

    private func filterLabel<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(LocalizedStringKey(title)).font(.scoreNote.weight(.semibold)).foregroundStyle(.secondary)
                .accessibilityHidden(true)
            content().labelsHidden().tint(.primary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func overview(_ entries: [PlayerMatchEntry], _ totals: AnalyticsTotals, playerName: String) -> some View {
        let completed = entries.filter { $0.match.effectiveStatus == .completed }
        let wins = completed.filter(\.won).count
        let decided = completed.filter { rivals(in: $0).count > 0 }
        let competitiveWins = decided.filter(\.won).count
        let checkoutVisits = totals.checkouts.values.reduce(CheckoutSample(), AnalyticsTotals.combine)
        let doubles = totals.doubles.values.reduce(CheckoutSample(), AnalyticsTotals.combine)
        if isTablet {
            Picker("Overview", selection: $overviewPage) {
                Text("Overview").tag(0)
                Text("Scoring trend").tag(1)
                Text("Scoring milestones").tag(2)
                if opponent != nil { Text("Head-to-head").tag(3) }
            }.matchPicker()
        }
        if !isTablet || overviewPage == 0 {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: desktopSize(142, mac: 190)), spacing: 10)], spacing: 10) {
                metric("3-dart average", decimal(totals.average), "chart.line.uptrend.xyaxis")
                metric("First-nine average", decimal(totals.firstNine), "9.circle")
                metric("Wins / losses", decided.isEmpty ? "—" : "\(competitiveWins) / \(decided.count - competitiveWins)", "trophy", positive: competitiveWins > 0)
                metric("Win rate", ratio(competitiveWins, decided.count), "percent")
                metric("Checkout per visit", ratio(checkoutVisits.finishes, checkoutVisits.opportunities), "flag.checkered")
                metric("Double conversion", ratio(doubles.finishes, doubles.opportunities), "scope")
                metric("Best visit", integer(totals.bestVisit), "bolt")
                metric("Highest checkout", integer(totals.highestCheckout), "flag.checkered", positive: totals.highestCheckout != nil)
                metric("Fastest won leg", integer(totals.bestLeg), "timer", positive: totals.bestLeg != nil)
                metric("Darts per won leg", decimal(totals.wonLegs > 0 ? Double(totals.legDarts) / Double(totals.wonLegs) : nil), "scope")
                metric("Visit deviation", decimal(totals.consistency), "waveform.path")
                metric("Completed wins", integer(completed.isEmpty ? nil : wins), "checkmark.seal")
            }
        }
        if !isTablet || overviewPage == 1 { trend(entries) }
        if !isTablet || overviewPage == 2 {
            card("Scoring milestones") {
                let rows = [
                    ("60+", totals.visits > 0 ? totals.sixty : nil),
                    ("100+", totals.scoringRecords > 0 ? totals.hundreds : nil),
                    ("140+", totals.scoringRecords > 0 ? totals.oneForties : nil),
                    ("180", totals.scoringRecords > 0 ? totals.maximums : nil)
                ]
                Chart(rows.filter { $0.1 != nil }, id: \.0) { row in
                    BarMark(x: .value("Visits", row.1 ?? 0), y: .value("Score", row.0))
                        .foregroundStyle(row.0 == "180" ? DartPalette.green : DartPalette.red)
                        .cornerRadius(4)
                }.frame(height: 164)
                if isTablet {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 130))]) {
                        ForEach(rows, id: \.0) { row in
                            LabeledContent(row.0, value: integer(row.1)).padding(.horizontal, 8)
                        }
                    }
                } else {
                    ForEach(rows, id: \.0) { row in LabeledContent(row.0, value: integer(row.1)) }
                }
                Text("Threshold counts overlap. 60+ requires detailed tracking; visit deviation is the standard deviation of credited visit totals, including busts as zero.")
                    .font(.scoreNote).foregroundStyle(.secondary)
            }
        }
        if let opponent, !isTablet || overviewPage == 3 {
            let compared = entries.flatMap(rivals).filter { identity($0) == opponent }
            let other = compared.reduce(into: AnalyticsTotals()) { $0.add($1) }
            card("Head-to-head") {
                if let playerAverage = totals.average, let opponentAverage = other.average {
                    Chart {
                        BarMark(x: .value("Average", playerAverage), y: .value("Side", "Profile"))
                            .foregroundStyle(DartPalette.green)
                        BarMark(x: .value("Average", opponentAverage), y: .value("Side", "Opponent"))
                            .foregroundStyle(DartPalette.red)
                    }
                    .frame(height: 100)
                    .accessibilityLabel("Three-dart average comparison")
                }
                LabeledContent(playerName, value: decimal(totals.average))
                LabeledContent(compared.first?.name ?? "Opponent", value: decimal(other.average))
                Text("Dart-weighted averages in shared matches. Wins and losses include completed competitive matches only.")
                    .font(.scoreNote).foregroundStyle(.secondary)
            }
        }
    }

    private func trend(_ entries: [PlayerMatchEntry]) -> some View {
        let recent = Array(entries.filter { $0.player.dartsThrown > 0 }.prefix(120).reversed())
        let change: Double? = if recent.count >= 10 {
            average(of: recent.suffix(5)) - average(of: recent.dropLast(5).suffix(5))
        } else { nil }
        let selected = selectedDate.flatMap { date in
            recent.min { abs($0.match.playedAt.timeIntervalSince(date)) < abs($1.match.playedAt.timeIntervalSince(date)) }
        }
        return card("Scoring trend") {
            if recent.isEmpty {
                Text("No scoring visits in this selection.").foregroundStyle(.secondary)
            } else {
                Chart {
                    ForEach(recent) { entry in
                        LineMark(x: .value("Date", entry.match.playedAt), y: .value("3-dart average", entry.player.average))
                            .foregroundStyle(DartPalette.red)
                        PointMark(x: .value("Date", entry.match.playedAt), y: .value("3-dart average", entry.player.average))
                            .foregroundStyle(DartPalette.red)
                    }
                    if let selected {
                        RuleMark(x: .value("Selected match", selected.match.playedAt)).foregroundStyle(DartPalette.green)
                    }
                }
                .chartXSelection(value: Binding(
                    get: { selectedDate },
                    set: { if let date = $0 { selectedDate = date } }
                ))
                .chartOverlay { proxy in
                    GeometryReader { geometry in
                        Color.clear.contentShape(Rectangle())
                            .simultaneousGesture(SpatialTapGesture().onEnded { tap in
                                guard let plotFrame = proxy.plotFrame else { return }
                                let frame = geometry[plotFrame]
                                guard frame.contains(tap.location) else { return }
                                selectedDate = proxy.value(atX: tap.location.x - frame.minX, as: Date.self)
                            })
                    }
                }
                .frame(height: isTablet ? 184 : desktopSize(220, mac: 285))
                if let selected {
                    LabeledContent(selected.match.playedAt.formatted(date: .abbreviated, time: .omitted), value: decimal(selected.player.average))
                }
                if let change {
                    Label(
                        "\(change.formatted(.number.sign(strategy: .always()).precision(.fractionLength(1)))) points · last 5 vs. previous 5",
                        systemImage: change > 0 ? "arrow.up.right" : change < 0 ? "arrow.down.right" : "minus"
                    )
                    .font(.scoreNote)
                    .foregroundStyle(change > 0 ? DartPalette.green : Color.secondary)
                }
                Text("3-dart average per match · latest 120 scoring matches")
                    .font(.scoreNote).foregroundStyle(.secondary)
            }
        }
    }

    private func average(of entries: ArraySlice<PlayerMatchEntry>) -> Double {
        let darts = entries.reduce(0) { $0 + $1.player.dartsThrown }
        let weighted = entries.reduce(0.0) { $0 + $1.player.average * Double($1.player.dartsThrown) }
        return weighted / Double(darts)
    }

    @ViewBuilder
    private func checkout(_ totals: AnalyticsTotals) -> some View {
        let visits = totals.checkouts.values.reduce(CheckoutSample(), AnalyticsTotals.combine)
        let doubles = totals.doubles.values.reduce(CheckoutSample(), AnalyticsTotals.combine)
        if visits.opportunities == 0 && doubles.opportunities == 0 {
            ContentUnavailableView("No checkout opportunities recorded", systemImage: "flag.checkered",
                                   description: Text("Detailed checkout analytics appear after eligible double-out visits."))
        } else {
            if isTablet {
                Picker("Checkout", selection: $checkoutPage) {
                    Text("Overview").tag(0)
                    Text("By starting score").tag(1)
                    Text("By finishing target").tag(2)
                }.matchPicker()
            }
            if !isTablet || checkoutPage == 0 {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: desktopSize(145, mac: 190)))], spacing: 10) {
                    metric("Checkout per visit", ratio(visits.finishes, visits.opportunities), "flag.checkered", positive: visits.finishes > 0)
                    metric("Double conversion", ratio(doubles.finishes, doubles.opportunities), "scope", positive: doubles.finishes > 0)
                }
            }
            if !isTablet || checkoutPage == 1 {
                checkoutBreakdown("By starting score", data: totals.checkouts, double: false)
            }
            if !isTablet || checkoutPage == 2 {
                checkoutBreakdown("By finishing target", data: totals.doubles, double: true)
            }
            if !isTablet || checkoutPage == 0 {
                let measured = totals.doubles.filter { $0.value.opportunities >= 5 }.sorted { $0.key < $1.key }
                if measured.count >= 2,
                   let strongest = measured.max(by: { conversion($0.value) < conversion($1.value) }),
                   let weakest = measured.min(by: { conversion($0.value) < conversion($1.value) }),
                   conversion(strongest.value) > conversion(weakest.value) {
                    card("Finishing strengths and practice targets") {
                        LabeledContent("Highest conversion · \(doubleTarget(strongest.key))", value: ratio(strongest.value.finishes, strongest.value.opportunities))
                        LabeledContent("Lowest conversion · \(doubleTarget(weakest.key))", value: ratio(weakest.value.finishes, weakest.value.opportunities))
                        Text("Targets need at least five measured opportunities to qualify.").font(.scoreNote).foregroundStyle(.secondary)
                    }
                }
                Text("Checkout conversion counts eligible visits. Double conversion counts individually entered darts thrown with a legal one-dart finish available. It measures conversion from that position; intended targets and misses at a specific double are not recorded.")
                    .font(.scoreNote).foregroundStyle(.secondary)
            }
        }
    }

    private func conversion(_ sample: CheckoutSample) -> Double {
        Double(sample.finishes) / Double(sample.opportunities)
    }

    private func doubleTarget(_ score: Int) -> String { score == 50 ? "Bull" : "D\(score / 2)" }

    private func checkoutBreakdown(_ title: String, data: [Int: CheckoutSample], double: Bool) -> some View {
        card(title) {
            if data.isEmpty { Text("No measurements").foregroundStyle(.secondary) }
            ForEach(data.keys.sorted(), id: \.self) { score in
                if let item = data[score] {
                    LabeledContent(double ? doubleTarget(score) : "\(score)",
                                   value: "\(item.finishes)/\(item.opportunities) · \(ratio(item.finishes, item.opportunities))")
                }
            }
        }
    }

    private func matchHistory(_ entries: [PlayerMatchEntry]) -> some View {
        ForEach(entries) { entry in
            card(entry.match.playedAt.formatted(date: .abbreviated, time: .shortened)) {
                LabeledContent("X01 · \(entry.match.gameScore)", value: entry.match.effectiveStatus == .abandoned ? "Abandoned" : entry.won ? "Won" : "Lost")
                LabeledContent("3-dart average", value: decimal(entry.player.dartsThrown > 0 ? entry.player.average : nil))
            }
        }
    }
}

private struct PlayerMatchEntry: Identifiable {
    let match: MatchRecord
    let player: MatchPlayerResult
    var id: UUID { match.id }
    var won: Bool { match.effectiveStatus == .completed && match.winnerName.caseInsensitiveCompare(player.name) == .orderedSame }
}

struct StatisticsDashboardView: View {
    @State private var progressPage = false
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.dynamicTypeSize) private var type
    @State private var selectedMode: MatchMode?
    @ObservedObject private var profiles = PlayerProfileStore.shared
    @ObservedObject private var history = MatchHistoryStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var playerID: UUID?
    @State private var rivalID: UUID?
    @State private var limit = 10
    @State private var detail: PlayerProfile?

    private var selected: PlayerProfile? {
        profiles.profiles.first { $0.id == playerID } ?? profiles.profiles.first
    }

    var body: some View {
        ScreenStack {
            ScrollView {
                VStack(alignment: .leading, spacing: isTablet ? 12 : 20) {
                    if !usesFullScreens {
                        Label("Statistika", systemImage: "chart.xyaxis.line")
                            .font(.largeTitle.bold()).foregroundStyle(DartPalette.green)
                    }
                    ModePicker(selection: $selectedMode)
                    if let selectedMode {
                        if let selected {
                            Menu {
                                ForEach(profiles.profiles) { item in
                                    Button(item.name) { playerID = item.id }
                                }
                            } label: {
                                HStack {
                                    ProfileAvatarView(profile: selected, size: 44)
                                    Text(selected.name).font(.title3.bold())
                                    Image(systemName: "chevron.up.chevron.down").font(.scoreNote)
                                }
                            }.buttonStyle(.plain)
                            DisclosureGroup("Svi režimi · Lični rekordi") {
                                ModeCareer(player: selected)
                            }
                            ModeDashboard(mode: selectedMode, profile: selected).id(selectedMode)
                        } else {
                            ContentUnavailableView("Nema profila", systemImage: "person.crop.circle",
                                description: Text("Izaberi profil pre početka igre ili treninga. Rezultati gostiju su u istoriji."))
                        }
                    } else {
                        #if os(macOS)
                        HStack {
                            Text("Globalni pregled").font(.scoreHeading)
                            Text("\(profiles.profiles.count) igrača · \(history.matches.count) mečeva")
                                .foregroundStyle(.secondary)
                            Spacer()
                            if let selected {
                                Button("Detaljna statistika") { detail = selected }
                                    .sportsButton(prominent: true)
                            }
                        }
                        #else
                        if isTablet {
                            HStack {
                                Text("Globalni pregled").font(.scoreHeading)
                                Spacer()
                                Text("\(profiles.profiles.count) igrača · \(history.matches.count) mečeva")
                            }.padding().sportsSurface()
                        } else {
                            card("Globalni pregled") {
                                Text("\(profiles.profiles.count) igrača · \(history.matches.count) mečeva")
                            }
                        }
                        #endif
                        if let selected {
                            if isTablet {
                                Picker("Statistika", selection: $progressPage) {
                                    Text("Poređenje sa igračem").tag(false)
                                    Text("Napredak").tag(true)
                                }.matchPicker()
                            }
                            if !isTablet || !progressPage {
                                comparisonRow {
                                    Menu {
                                        ForEach(profiles.profiles) { profile in
                                            Button(profile.name) {
                                                playerID = profile.id
                                                if rivalID == profile.id { rivalID = nil }
                                            }
                                        }
                                    } label: {
                                        playerCard(selected, title: "Statistika igrača", color: DartPalette.green)
                                    }
                                    .buttonStyle(.plain)
                                    Menu {
                                        Button("Bez poređenja") { rivalID = nil }
                                        ForEach(profiles.profiles.filter { $0.id != selected.id }) { profile in
                                            Button(profile.name) { rivalID = profile.id }
                                        }
                                    } label: {
                                        if let rival = profiles.profiles.first(where: { $0.id == rivalID && $0.id != selected.id }) {
                                            playerCard(rival, title: "Poređenje sa igračem", color: DartPalette.red)
                                        } else {
                                            Label("Izaberi igrača za poređenje", systemImage: "person.badge.plus")
                                                #if os(macOS)
                                                .frame(minHeight: 58)
                                                .font(.scoreHeading)
                                                #endif
                                                .foregroundStyle(DartPalette.red)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .padding().sportsSurface(radius: 16)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                }
                                comparisonRow {
                                    summary(selected)
                                    if let rival = profiles.profiles.first(where: { $0.id == rivalID && $0.id != selected.id }) {
                                        summary(rival)
                                    }
                                }
                            }
                            if !isTablet || progressPage {
                                #if os(macOS)
                                HStack {
                                    Text("Poslednji mečevi").font(.scoreHeading)
                                    Spacer()
                                    macSegments([5, 10, 20], selection: $limit) { String($0) }.frame(maxWidth: 390)
                                }
                                #else
                                Picker("Poslednji mečevi", selection: $limit) {
                                    ForEach([5, 10, 20], id: \.self) { Text("\($0)").tag($0) }
                                }.matchPicker()
                                #endif
                                card("Napredak · prosek po meču") {
                                    if history.playerEntries(for: selected).isEmpty {
                                        Text("Još nema odigranih mečeva")
                                    } else {
                                        Chart {
                                            progress(selected, color: DartPalette.green)
                                            if let rival = profiles.profiles.first(where: { $0.id == rivalID && $0.id != selected.id }) {
                                                progress(rival, color: DartPalette.red)
                                            }
                                        }.frame(height: desktopSize(220, mac: 285))
                                    }
                                }
                            }
                            #if !os(macOS)
                            Button("Detaljna statistika") { detail = selected }
                                .sportsButton(prominent: true)
                            #endif
                        } else {
                            ContentUnavailableView("Nema profila", systemImage: "person.crop.circle")
                        }
                    }
                }.padding().frame(maxWidth: desktopSize(900, mac: 1160)).frame(maxWidth: .infinity)
            }
            .background(AppBackground(library: true))
            .tint(DartPalette.green)
            .navigationTitle(usesFullScreens ? Text("Statistika") : Text(""))
            .toolbar { ToolbarItem(placement: usesFullScreens ? .screenBack : .automatic) { ScreenBack(fallback: "Gotovo") { dismiss() } } }
            .appScreen(item: $detail) { PlayerStatisticsView(profile: $0) }
            .onAppear { playerID = selected?.id }
        }
    }

    @ViewBuilder private func comparisonRow<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        #if os(macOS)
        HStack(alignment: .top, spacing: 16) { content() }
        #else
        if isTablet && widthClass == .regular && !type.isAccessibilitySize {
            HStack(alignment: .top, spacing: 16) { content() }
        } else { content() }
        #endif
    }

    private func summary(_ profile: PlayerProfile) -> some View {
        let stats = history.statisticsSummary(for: profile)
        #if os(macOS)
        return card(profile.name) {
            Text("\(stats.matches) mečeva · \(stats.wins) pobeda").foregroundStyle(.secondary)
            HStack(spacing: 28) {
                Label("AVG \(stats.average, specifier: "%.1f")", systemImage: "scope")
                Label("Checkout \(stats.checkout / 100, format: .percent.precision(.fractionLength(1)))", systemImage: "checkmark.circle")
            }
            .font(.system(size: 24, weight: .bold, design: .rounded))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
        }
        #else
        return card(profile.name) {
            Text("\(stats.matches) mečeva · \(stats.wins) pobeda")
            Text("AVG \(stats.average, specifier: "%.1f") · Checkout \(stats.checkout / 100, format: .percent.precision(.fractionLength(1)))")
        }
        #endif
    }

    private func playerCard(_ profile: PlayerProfile, title: LocalizedStringKey, color: Color) -> some View {
        HStack(spacing: 14) {
            ProfileAvatarView(profile: profile, size: 58)
                .overlay(Circle().stroke(color, lineWidth: 3))
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.scoreNote.weight(.semibold)).foregroundStyle(color)
                Text(verbatim: profile.name).font(.title2.bold()).foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)
            }
            Spacer(minLength: 8)
            Image(systemName: "chevron.up.chevron.down").foregroundStyle(color)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(color.opacity(0.55), lineWidth: 1.5))
        .accessibilityElement(children: .combine)
        .accessibilityHint("Dodirni za promenu igrača")
    }

    @ChartContentBuilder
    private func progress(_ profile: PlayerProfile, color: Color) -> some ChartContent {
        let entries = Array(history.playerEntries(for: profile)
            .filter { $0.match.effectiveStatus == .completed }
            .sorted { $0.match.playedAt > $1.match.playedAt }.prefix(limit).reversed())
        ForEach(Array(entries.enumerated()), id: \.offset) { index, entry in
            LineMark(x: .value("Meč", index + 1), y: .value("Prosek", entry.player.average), series: .value("Igrač", profile.id.uuidString))
                .foregroundStyle(color)
            PointMark(x: .value("Meč", index + 1), y: .value("Prosek", entry.player.average))
                .foregroundStyle(color)
        }
    }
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
        let darts = completed.reduce(0) { $0 + $1.player.dartsThrown }
        let weighted = completed.reduce(0.0) { $0 + $1.player.average * Double($1.player.dartsThrown) }
        let average = darts > 0 ? weighted / Double(darts) : 0
        let checkoutVisits = completed.reduce(into: CheckoutSample()) { result, entry in
            if let visits = entry.player.analytics?.checkoutVisits {
                result = visits.values.reduce(result, AnalyticsTotals.combine)
            }
        }
        let checkout = checkoutVisits.opportunities == 0 ? 0 : Double(checkoutVisits.finishes) / Double(checkoutVisits.opportunities) * 100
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
