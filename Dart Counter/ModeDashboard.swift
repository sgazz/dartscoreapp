import SwiftUI
import Charts

private extension View {
    func resultsPanel() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(16).sportsSurface(radius: 18)
    }
}

struct ModePicker: View {
    @Binding var selection: MatchMode?
    var body: some View {
        #if os(macOS)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
            tab(nil)
            ForEach(MatchMode.allCases) { mode in tab(mode) }
        }.padding(.vertical, 10)
        .accessibilityLabel("Režim igre")
        #else
        HStack(spacing: 8) {
            if isTablet {
                Label(selection?.title ?? "X01", systemImage: selection?.icon ?? "scope")
                    .font(.scoreHeading).padding(.horizontal)
                Spacer()
            } else {
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        tab(nil).id("X01")
                        ForEach(MatchMode.allCases) { mode in tab(mode).id(mode.rawValue) }
                    }
                    .padding(.vertical, 4)
                }
                .onChange(of: selection, initial: true) { _, mode in
                    proxy.scrollTo(mode?.rawValue ?? "X01", anchor: .center)
                }
            }
            }
            Menu {
                Button("X01") { selection = nil }
                Section(isTablet ? LocalizedStringKey("Režimi igre") : LocalizedStringKey("Drugi režimi")) {
                    ForEach(MatchMode.allCases.filter { !$0.practice }) { mode in
                        Button(mode.title, systemImage: mode.icon) { selection = mode }
                    }
                }
                Section("Trening") {
                    ForEach(MatchMode.allCases.filter(\.practice)) { mode in
                        Button(mode.title, systemImage: mode.icon) { selection = mode }
                    }
                }
            } label: {
                if isTablet {
                    Label("Izaberi režim", systemImage: "chevron.up.chevron.down")
                        .font(.headline).padding(.horizontal).frame(minHeight: 48).sportsSurface()
                } else {
                    Image(systemName: "list.bullet").frame(width: 44, height: 44)
                }
            }
            .foregroundStyle(.primary)
            .accessibilityLabel("Izaberi režim")
        }
        .accessibilityLabel("Režim igre")
        #endif
    }

    private func tab(_ mode: MatchMode?) -> some View {
        let chosen = mode == selection
        return Button {
            selection = mode
        } label: {
            Label(mode?.title ?? "X01", systemImage: mode?.icon ?? "scope")
                .font(.scoreBody.bold())
                #if os(macOS)
                .lineLimit(1).minimumScaleFactor(0.68)
                .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 46)
                #else
                .padding(.horizontal, 14).frame(minHeight: 44)
                #endif
                .foregroundStyle(chosen ? Color.white : Color.primary)
                .background(chosen ? DartPalette.darkGreen : Color.primary.opacity(0.08), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}

struct ModeSyncNotice: View {
    @ObservedObject private var data = ModeResults.shared
    var body: some View {
        if data.storageError {
            Label("Statistika dodatnih režima nije sačuvana. Proveri lokalne podatke.", systemImage: "exclamationmark.triangle")
        } else if data.syncLimited {
            Label("iCloud je ograničen. Cela istorija ostaje na ovom uređaju.", systemImage: "icloud.slash")
        }
    }
}

struct ModeHistory: View {
    let mode: MatchMode
    @ObservedObject private var data = ModeResults.shared
    var body: some View {
        let results = data.entries.filter { $0.mode == mode }
        if results.isEmpty {
            ContentUnavailableView("Još nema rezultata", systemImage: mode.icon)
        } else {
            MatchPages(count: results.count, rowHeight: 232) { range in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        ForEach(results[range]) { result in ModeResultCard(result: result) }
                    }.padding().frame(maxWidth: desktopSize(920, mac: 1120)).frame(maxWidth: .infinity)
                }
            }
        }
    }
}

private struct ModeResultCard: View {
    let result: ModeResult
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(result.mode.title, systemImage: result.mode.icon).font(.scoreHeading)
                Spacer()
                Text(result.date.formatted(date: .abbreviated, time: .shortened))
                    .font(.scoreNote).foregroundStyle(.secondary)
            }
            ForEach(result.players) { player in
                HStack {
                    if player.won {
                        Image(systemName: result.mode == .checkout ? "checkmark.circle.fill" : "trophy.fill")
                            .foregroundStyle(DartPalette.gold)
                            .accessibilityLabel(result.mode == .checkout ? "Uspešan izlaz" : "Pobednik")
                    }
                    Text(verbatim: player.name).fontWeight(player.won ? .bold : .regular)
                    if player.profileID == nil { Text("Gost").font(.scoreNote).foregroundStyle(.secondary) }
                    Spacer()
                    value(player).font(.scoreHeading).monospacedDigit()
                }
            }
        }.resultsPanel()
    }

    private func value(_ player: ModePlayer) -> Text {
        switch result.mode {
        case .cup: Text(verbatim: player.placement.map { "#\($0)" } ?? "—")
        case .duel: player.won ? Text("Pobeda") : Text("Poraz")
        case .around: Text("\(player.darts) strelica")
        case .cricket: Text(verbatim: "\(player.score) · \(ModeSummary.number(player.mpr)) MPR")
        case .killer: Text("\(player.eliminations) eliminacija")
        case .shanghai: Text(verbatim: player.shanghai ? "Shanghai · \(player.score)" : "\(player.score)")
        case .checkout: Text(verbatim: "\(player.score)  " + (player.won ? "✓" : "×"))
        default: Text(verbatim: "\(player.score)")
        }
    }
}

struct ModeDashboard: View {
    @State private var page = 0
    let mode: MatchMode
    let profile: PlayerProfile
    @ObservedObject private var data = ModeResults.shared
    @State private var rival: UUID?
    @State private var period = 0
    @State private var opponent: UUID?

    var body: some View {
        let all = ModeSummary(mode, records: data.entries, profile: profile.id)
        let ids = Set(all.matches.flatMap { $0.players.compactMap(\.profileID) }).subtracting([profile.id])
        let others = PlayerProfileStore.shared.profiles.filter { ids.contains($0.id) }
        let filtered = all.matches.filter { match in
            opponent == nil || match.players.contains { $0.profileID == opponent }
        }
        let cutoff = Calendar.current.date(byAdding: .day, value: -period, to: Date()) ?? Date()
        let records = period == 10 ? Array(filtered.prefix(10)) : filtered.filter { period == 0 || $0.date >= cutoff }
        let summary = ModeSummary(mode, records: records, profile: profile.id)
        VStack(alignment: .leading, spacing: 16) {
            ModeSyncNotice()
            if all.rows.isEmpty {
                ContentUnavailableView("Još nema rezultata", systemImage: mode.icon,
                    description: Text("Izaberi profil pre početka igre ili treninga. Rezultati gostiju su u istoriji."))
            } else {
                Picker("Period", selection: $period) {
                    Text("Sve").tag(0)
                    Text("Zadnjih 10").tag(10)
                    Text("30 dana").tag(30)
                    Text("90 dana").tag(90)
                }.matchPicker().frame(maxWidth: 550)
                if mode.competitive && !others.isEmpty {
                    Picker("Protivnik", selection: $opponent) {
                        Text("Svi protivnici").tag(UUID?.none)
                        ForEach(others) { Text($0.name).tag(Optional($0.id)) }
                    }.pickerStyle(.menu)
                }
                if summary.rows.isEmpty {
                    ContentUnavailableView("Još nema rezultata", systemImage: mode.icon)
                } else {
                    if isTablet {
                        Picker("Statistika", selection: $page) {
                            Text("Statistika").tag(0)
                            Text("Dashboard").tag(1)
                            Text("Nedavni rezultati").tag(2)
                        }.matchPicker().frame(minHeight: 48)
                    }
                    if !isTablet || page == 0 {
                        stats(summary)
                        if mode == .cricket {
                            Text("MPR je broj važećih oznaka na tri strelice.").font(.scoreNote).foregroundStyle(.secondary)
                        }
                    }
                    if !isTablet || page == 1 {
                        if summary.rows.count > 1 { progress(summary) }
                        else if isTablet { stats(summary) }
                        if !summary.fields.isEmpty { TargetGrid(mode: mode, fields: summary.fields) }
                        if mode == .cricket {
                            if !summary.aims.isEmpty {
                                TargetGrid(mode: mode, fields: summary.aims, intended: true)
                            } else {
                                Text("Za preciznost po broju izaberi cilj pre bacanja u Cricketu.")
                                    .font(.scoreBody).foregroundStyle(.secondary)
                            }
                        }
                        if mode.competitive { comparison(summary) }
                    }
                    if !isTablet || page == 2 {
                        Label("Nedavni rezultati", systemImage: "clock.arrow.circlepath").font(.scoreHeading)
                        ForEach(summary.matches.prefix(5)) { result in ModeResultCard(result: result) }
                    }
                }
            }
        }
        .onChange(of: profile.id) { _, _ in rival = nil; opponent = nil }
        .onChange(of: mode) { _, _ in rival = nil; opponent = nil }
    }

    private func stats(_ summary: ModeSummary) -> some View {
        let metrics = summary.metrics
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: desktopSize(135, mac: 190)), spacing: 10)], spacing: 10) {
            ForEach(metrics.indices, id: \.self) { i in
                let item = metrics[i]
                VStack(alignment: .leading, spacing: 6) {
                    Text(LocalizedStringKey(item.0)).font(.scoreNote.bold()).foregroundStyle(.primary.opacity(0.78))
                        .lineLimit(2, reservesSpace: true)
                    Text(verbatim: item.1)
                        #if os(macOS)
                        .font(.system(size: 31, weight: .heavy, design: .rounded))
                        #else
                        .font(.system(.title2, design: .rounded, weight: .bold))
                        #endif
                        .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                }.resultsPanel().accessibilityElement(children: .combine)
            }
        }
    }

    private func progress(_ summary: ModeSummary) -> some View {
        let points = summary.trend
        return VStack(alignment: .leading, spacing: 10) {
            Label("Napredak", systemImage: "chart.xyaxis.line").font(.scoreHeading)
            Text(LocalizedStringKey(summary.trendLabel)).font(.scoreBody)
            if mode == .checkout || mode == .duel {
                Text("Pokretni prosek poslednjih 10 rezultata").font(.scoreNote).foregroundStyle(.secondary)
            }
            Chart(points) { point in
                LineMark(x: .value("Redni broj", point.id), y: .value("Rezultat", point.value))
                    .foregroundStyle(DartPalette.green)
                PointMark(x: .value("Redni broj", point.id), y: .value("Rezultat", point.value))
                    .foregroundStyle(DartPalette.green)
                    .accessibilityLabel(Text(point.date, style: .date))
            }
            .frame(height: 175)
            if let first = points.first, let last = points.last {
                HStack {
                    Text(first.date, style: .date)
                    Spacer()
                    Text(last.date, style: .date)
                }.font(.scoreNote).foregroundStyle(.secondary)
            }
        }.resultsPanel()
    }

    @ViewBuilder private func comparison(_ summary: ModeSummary) -> some View {
        let opponents = summary.matches.filter { $0.players.count == 2 }.flatMap(\.players)
        let ids = Set(opponents.compactMap(\.profileID)).subtracting([profile.id])
        let rivals = PlayerProfileStore.shared.profiles.filter { ids.contains($0.id) }
        if let other = rivals.first(where: { $0.id == rival }) ?? rivals.first {
            let pair = summary.headToHead(profile: profile.id, rival: other.id)
            VStack(alignment: .leading, spacing: 12) {
                Label("Međusobni dueli", systemImage: "person.2.fill").font(.scoreHeading)
                if rivals.count > 1 {
                    Picker("Protivnik", selection: Binding(get: { other.id }, set: { rival = $0 })) {
                        ForEach(rivals) { item in Text(item.name).tag(item.id) }
                    }.pickerStyle(.menu)
                }
                HStack {
                    Text(profile.name).frame(maxWidth: .infinity)
                    Text(verbatim: "\(pair.wins) : \(pair.losses)").font(.title.bold()).monospacedDigit()
                    Text(other.name).frame(maxWidth: .infinity)
                }
                let shared = summary.matches.filter { $0.players.count == 2 && $0.players.contains { $0.profileID == other.id } }
                let left = ModeSummary(mode, records: shared, profile: profile.id)
                let right = ModeSummary(mode, records: shared, profile: other.id)
                HStack {
                    Text(left.record).bold().frame(maxWidth: .infinity)
                    Text(LocalizedStringKey(left.recordLabel)).font(.scoreNote)
                    Text(right.record).bold().frame(maxWidth: .infinity)
                }
            }.resultsPanel()
        }
    }
}

struct TargetGrid: View {
    let mode: MatchMode
    let fields: [Int: TargetCount]
    var intended = false
    private var distribution: Bool { !intended && (mode == .cricket || mode == .killer) }
    private var targets: [Int] {
        switch mode {
        case .cricket: [20, 19, 18, 17, 16, 15, 25]
        case .around: Array(1...20) + [25]
        case .bobs, .shanghai: Array(1...20)
        default: fields.keys.sorted()
        }
    }
    private func label(_ target: Int) -> String {
        if mode == .bobs { return "D\(target)" }
        if target == 25 && mode != .checkout { return "Bull" }
        return String(target)
    }
    var body: some View {
        let maximum = max(1, fields.values.map(\.hits).max() ?? 0)
        let weakest = targets.compactMap { key -> Int? in fields[key] == nil ? nil : key }
            .min { (fields[$0]?.rate ?? 0) < (fields[$1]?.rate ?? 0) }
        VStack(alignment: .leading, spacing: 10) {
            Label(distribution ? "Pogoci po poljima" : "Preciznost po cilju", systemImage: "square.grid.3x3.fill")
                .font(.scoreHeading)
            if distribution {
                Text("Jača boja označava više pogodaka.")
                    .font(.scoreNote).foregroundStyle(.secondary)
            } else if intended {
                Text("Samo strelice sa unapred izabranim ciljem.").font(.scoreNote).foregroundStyle(.secondary)
            } else if let weakest {
                HStack { Text("Najniža preciznost"); Text(label(weakest)).bold() }
                    .font(.scoreBody)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 6)], spacing: 6) {
                ForEach(targets, id: \.self) { target in
                    let cell = fields[target] ?? TargetCount()
                    let intensity = distribution ? Double(cell.hits) / Double(maximum) : cell.rate
                    VStack(spacing: 3) {
                        Text(label(target)).font(.scoreHeading)
                        Text(distribution ? String(cell.hits) : ModeSummary.rate(cell.hits, cell.attempts))
                            .font(.scoreBody.bold())
                        if !distribution { Text(verbatim: "\(cell.hits)/\(cell.attempts)").font(.scoreDetail) }
                    }
                    .monospacedDigit()
                    .frame(maxWidth: .infinity, minHeight: 70)
                    .background(DartPalette.green.opacity(0.05 + intensity * 0.38), in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityElement(children: .combine)
                }
            }
        }.resultsPanel()
    }
}

struct ModeCareer: View {
    let player: PlayerProfile
    @ObservedObject private var data = ModeResults.shared
    var body: some View {
        let summaries = MatchMode.allCases.map { ModeSummary($0, records: data.entries, profile: player.id) }
            .filter { !$0.rows.isEmpty }
        if !summaries.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Label("Dostignuća", systemImage: "medal.fill").font(.scoreHeading).foregroundStyle(DartPalette.gold)
                ForEach(summaries, id: \.mode) { summary in
                    HStack {
                        VStack(alignment: .leading) {
                            Label(summary.mode.title, systemImage: summary.mode.icon).font(.scoreHeading)
                            Text(LocalizedStringKey(summary.recordLabel)).font(.scoreNote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(verbatim: summary.record).bold().monospacedDigit()
                    }
                }
            }.resultsPanel()
        }
    }
}
