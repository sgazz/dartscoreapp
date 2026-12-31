import Foundation

struct ModeSummary {
    let mode: MatchMode
    let rows: [ModePlayer]
    let matches: [ModeResult]
    let fields: [Int: TargetCount]

    init(_ mode: MatchMode, records: [ModeResult], profile: UUID) {
        self.mode = mode
        let pairs = records.compactMap { record -> (ModeResult, ModePlayer)? in
            guard record.mode == mode, let row = record.players.first(where: { $0.profileID == profile }) else { return nil }
            return (record, row)
        }
        rows = pairs.map { $0.1 }
        matches = pairs.map { $0.0 }
        var cells = [Int: TargetCount]()
        for row in rows {
            for (key, value) in row.fields {
                cells[key, default: TargetCount()].attempts += value.attempts
                cells[key, default: TargetCount()].hits += value.hits
            }
        }
        fields = cells
    }

    var aims: [Int: TargetCount] {
        var counts = [Int: TargetCount]()
        for row in rows {
            for (target, count) in row.intended ?? [:] {
                counts[target, default: TargetCount()].attempts += count.attempts
                counts[target, default: TargetCount()].hits += count.hits
            }
        }
        return counts
    }

    var wins: Int { rows.filter(\.won).count }
    var darts: Int { sum(\.darts) }
    func sum(_ key: KeyPath<ModePlayer, Int>) -> Int { rows.reduce(0) { $0 + $1[keyPath: key] } }
    static func number(_ value: Double) -> String { value.formatted(.number.precision(.fractionLength(0...2))) }
    static func rate(_ hits: Int, _ count: Int) -> String {
        guard count > 0 else { return "—" }
        return (Double(hits) / Double(count)).formatted(.percent.precision(.fractionLength(0...1)))
    }
    private func average(_ values: [Int]) -> String {
        guard !values.isEmpty else { return "—" }
        return Self.number(Double(values.reduce(0, +)) / Double(values.count))
    }
    var record: String {
        guard !rows.isEmpty else { return "—" }
        switch mode {
        case .cup: return rows.compactMap(\.placement).min().map { "#\($0)" } ?? "—"
        case .duel: return "\(wins) / \(rows.count)"
        case .cricket: return Self.number(rows.map(\.mpr).max() ?? 0) + " MPR"
        case .around: return String(rows.map(\.darts).min() ?? 0)
        case .killer: return String(rows.map(\.eliminations).max() ?? 0)
        case .checkout: return rows.filter(\.won).map(\.score).max().map(String.init) ?? "—"
        case .bobs, .highscore, .shanghai: return String(rows.map(\.score).max() ?? 0)
        }
    }
    var recordLabel: String {
        switch mode {
        case .cup: "Najbolji plasman"
        case .around: "Najmanje strelica"
        case .duel: "Pobede / dueli"
        case .killer: "Najviše eliminacija"
        case .checkout: "Najviši izlaz"
        case .cricket: "Najbolji MPR"
        default: "Lični rekord"
        }
    }
    var metrics: [(String, String)] {
        var result = [(String, String)]()
        let count = rows.count
        let scores = rows.map(\.score)
        if mode.competitive {
            result += [("Mečevi", String(count)), ("Pobede", String(wins)), ("Porazi", String(count - wins)),
                       ("Uspešnost", Self.rate(wins, count))]
        }
        if mode != .duel { result.append((recordLabel, record)) }
        switch mode {
        case .cup:
            result += [("Turniri", String(count)), ("Osvojeni kupovi", String(wins)),
                       ("Finala", String(rows.filter { ($0.placement ?? 99) <= 2 }.count)),
                       ("Treće mesto", String(rows.filter { $0.placement == 3 }.count))]
        case .cricket:
            result += [("MPR", darts > 0 ? Self.number(3 * Double(sum(\.marks)) / Double(darts)) : "—"),
                       ("Bull", String(fields[25]?.hits ?? 0)), ("Oznake", String(sum(\.marks)))]
        case .highscore:
            let rounds = rows.flatMap(\.rounds)
            result += [("Prosečan rezultat", average(scores)), ("Najbolja runda", String(rounds.max() ?? 0)),
                       ("Prosek runde", average(rounds)), ("180", String(rounds.filter { $0 == 180 }.count))]
        case .shanghai:
            result += [("Shanghai završnice", String(rows.filter(\.shanghai).count)),
                       ("Single", String(sum(\.singles))), ("Double", String(sum(\.doubles))),
                       ("Triple", String(sum(\.triples)))]
        case .killer:
            let values = rows.compactMap(\.killerAt)
            result += [("Eliminacije", String(sum(\.eliminations))), ("Izgubljeni životi", String(sum(\.livesLost))),
                       ("Strelice do Killer statusa", average(values)), ("Najbrži Killer", values.min().map(String.init) ?? "—")]
        case .around:
            result += [("Završeni treninzi", String(count)), ("Prosek strelica", average(rows.map(\.darts)))]
        case .bobs:
            result += [("Završeni treninzi", String(count)), ("Prosečan rezultat", average(scores))]
        case .checkout:
            result += [("Pokušaji", String(count)), ("Uspešni izlazi", String(wins)), ("Uspešnost", Self.rate(wins, count))]
        case .duel: break
        }
        if mode == .cricket, rows.contains(where: { $0.closedFields != nil }) {
            result.append(("Zatvorena polja", String(rows.compactMap(\.closedFields).reduce(0,+))))
        }
        if mode == .killer, rows.contains(where: { $0.attacks != nil }) {
            result.append(("Uspešnost napada", Self.rate(rows.compactMap(\.attackHits).reduce(0,+), rows.compactMap(\.attacks).reduce(0,+))))
        }
        if mode == .around, let fastest = rows.compactMap(\.elapsedSeconds).min() {
            result.append(("Najbrži krug", "\(fastest) s"))
        }
        if mode == .bobs {
            let ranked = fields.keys.sorted { a, b in
                let left = fields[a]?.rate ?? 0, right = fields[b]?.rate ?? 0
                return left == right ? a < b : left < right
            }
            if let low = ranked.first, let high = ranked.last {
                result += [("Najbolji double", "D\(high)"), ("Najslabiji double", "D\(low)")]
            }
        }
        if darts > 0 {
            result += [("Strelice", String(darts)), ("Preciznost", Self.rate(sum(\.hits), darts))]
        }
        return result
    }

    var trendLabel: String {
        switch mode {
        case .cup: "Plasman"
        case .duel, .checkout: "Procenat uspeha"
        case .cricket: "MPR"
        case .killer: "Eliminacije"
        case .around: "Strelice"
        default: "Rezultat"
        }
    }
    struct Point: Identifiable {
        let id: Int
        let date: Date
        let value: Double
    }
    var trend: [Point] {
        let values = rows.reversed().map { $0.performance(mode) }
        let dates = matches.reversed().map(\.date)
        return values.indices.suffix(30).map { index in
            let start = mode == .checkout || mode == .duel ? max(0, index - 9) : index
            let value = values[start...index].reduce(0, +) / Double(index - start + 1)
            return Point(id: index + 1, date: dates[index], value: value)
        }
    }

    // Compare only actual one-on-one encounters, never co-participants in the same bracket.
    func headToHead(profile: UUID, rival: UUID) -> (wins: Int, losses: Int) {
        let duels = matches.filter { $0.players.count == 2 && $0.players.contains { $0.profileID == rival } }
        let victories = duels.filter { $0.players.contains { $0.profileID == profile && $0.won } }.count
        return (victories, duels.count - victories)
    }
}
