import SwiftUI
import UniformTypeIdentifiers

nonisolated enum CareerCSV {
    static let template = """
    date,title,location,discipline,category,season,placement,awards,achievement,opponent,round,score,outcome
    2026-03-14,"Open, Novi Sad",Novi Sad,501,Seniori,2025/26,1,trophy|gold,,Alex,Final,5-3,win
    """

    struct Invalid: Error { let row: Int }
    private struct Key: Hashable {
        let player: UUID
        let day: Date
        let fields: [String]
        init(_ entry: CareerEntry) {
            player = entry.profileID
            day = Calendar(identifier: .gregorian).startOfDay(for: entry.date)
            fields = [entry.title, entry.location, entry.discipline, entry.category].map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            }
        }
    }

    static func additions(_ rows: [CareerEntry], existing: [CareerEntry]) -> [CareerEntry] {
        var known = Set(existing.map(Key.init))
        return rows.filter { known.insert(Key($0)).inserted }
    }

    static func read(_ data: Data, player: UUID) throws -> [CareerEntry] {
        guard var text = String(data: data, encoding: .utf8) else { throw Invalid(row: 1) }
        if text.first == "\u{feff}" { text.removeFirst() }
        let header = text.prefix { !$0.isNewline }
        let separator: Character = header.contains(";") ? ";" : ","
        let table = try parse(text, separator: separator)
        guard let first = table.first else { throw Invalid(row: 1) }
        let columns = first.map { $0.lowercased() }
        let supported = Set(template.prefix { !$0.isNewline }.split(separator: ",").map(String.init))
        guard Set(columns).count == columns.count, supported.isSuperset(of: columns),
              columns.contains("date"), columns.contains("title"), table.count > 1 else { throw Invalid(row: 1) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        var indices = [Key: Int]()
        var rows = [CareerEntry]()
        for (offset, values) in table.dropFirst().enumerated() {
            let invalid = Invalid(row: offset + 2)
            guard values.count == columns.count else { throw invalid }
            let fields = Dictionary(uniqueKeysWithValues: zip(columns, values))
            func value(_ name: String) -> String { fields[name] ?? "" }
            guard let date = formatter.date(from: value("date")), formatter.string(from: date) == value("date"),
                  !value("title").isEmpty else { throw invalid }
            let awards = try value("awards").split(separator: "|").map { token in
                guard let award = CareerAward(rawValue: token.trimmingCharacters(in: .whitespaces).lowercased()) else { throw invalid }
                return award
            }
            var event = CareerEntry(profileID: player, title: value("title"), date: date,
                                    location: value("location"), discipline: value("discipline"),
                                    category: value("category"), placement: value("placement"),
                                    achievement: value("achievement"), awards: Set(awards), season: value("season"))
            let key = Key(event)
            if let i = indices[key] {
                let previous = rows[i]
                guard previous.placement == event.placement, previous.season == event.season,
                      previous.achievement == event.achievement, previous.awards == event.awards else { throw invalid }
                event = previous
            }
            let outcome = CareerMatch.Outcome(rawValue: value("outcome").lowercased())
            guard outcome != nil || value("outcome").isEmpty else { throw invalid }
            if !value("opponent").isEmpty {
                let match = CareerMatch(opponent: value("opponent"), round: value("round"), score: value("score"), outcome: outcome)
                if !event.matches.contains(where: {
                    $0.opponent == match.opponent && $0.round == match.round && $0.score == match.score && $0.outcome == outcome
                }) { event.matches.append(match) }
            } else if !value("score").isEmpty || !value("round").isEmpty || outcome != nil { throw invalid }
            if let i = indices[key] { rows[i] = event }
            else { indices[key] = rows.count; rows.append(event) }
        }
        return rows
    }

    private static func parse(_ input: String, separator: Character) throws -> [[String]] {
        var records = [[String]]()
        var row = [String]()
        var field = ""
        var quoted = false
        var closed = false
        func finishField() {
            row.append(field.trimmingCharacters(in: .whitespacesAndNewlines))
            field = ""
            closed = false
        }
        func finishRow() {
            finishField()
            if row.count > 1 || row.first != "" { records.append(row) }
            row = []
        }
        for ch in input {
            if quoted {
                if ch == "\"" { quoted = false; closed = true }
                else { field.append(ch) }
            } else if ch == separator { finishField() }
            else if ch.isNewline { finishRow() }
            else if ch == "\"" && (closed || field.isEmpty) {
                if closed { field.append("\"") }
                quoted = true
                closed = false
            } else if closed || ch == "\"" { throw Invalid(row: records.count + 1) }
            else { field.append(ch) }
        }
        guard !quoted else { throw Invalid(row: records.count + 1) }
        finishRow()
        return records
    }
}

private nonisolated struct CSVTemplate: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    init() {}
    init(configuration: ReadConfiguration) throws { throw CocoaError(.fileReadUnsupportedScheme) }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(CareerCSV.template.utf8))
    }
}

struct CareerCSVView: View {
    let player: PlayerProfile
    @ObservedObject private var store = CareerStore.shared
    @State private var exporting = false
    @State private var importing = false
    @State private var rows: [CareerEntry] = []
    @State private var errorRow: Int?
    @State private var failure = false
    @State private var imported = 0
    @State private var loading = false

    var body: some View {
        let additions = CareerCSV.additions(rows, existing: store.entries)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                Text(player.name).font(.title2.bold())
                Text("Koristi UTF-8 i zarez ili tačku sa zarezom. Obavezne kolone su date (YYYY-MM-DD) i title. Zameni primer svojim rezultatima.")
                Text("Ponovi podatke nastupa za svaki meč. Ishodi: win, loss, draw, walkover. Priznanja: trophy, gold, silver, bronze, other. Više priznanja razdvoji znakom |.")
                    .font(.scoreBody)
                Button("Sačuvaj CSV šablon") { exporting = true }
                Button("Izaberi CSV datoteku") { importing = true }.disabled(loading)
                if loading { ProgressView() }
                if let errorRow { Text("Proveri CSV zapis broj \(errorRow). Ništa nije uvezeno.").foregroundStyle(DartPalette.cream) }
                if imported > 0 { Text("Uvezeno nastupa: \(imported)") }
                if !rows.isEmpty {
                    Text("Novi nastupi: \(additions.count) · Preskočeno: \(rows.count - additions.count)").font(.scoreHeading)
                    Text("Nastupi se uvoze kao završeni. Postojeći nastupi sa istim datumom, nazivom, mestom, disciplinom i kategorijom se preskaču.").font(.scoreNote)
                    ForEach(additions) { entry in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.title).bold()
                            Text(entry.date, style: .date)
                            Text([entry.location, entry.discipline, entry.category, entry.placement].filter { !$0.isEmpty }.joined(separator: " · "))
                            LabeledContent("Mečevi", value: entry.matches.count.formatted())
                            LabeledContent("Priznanja", value: entry.distinctions.count.formatted())
                        }.padding().background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 12))
                    }
                    if !additions.isEmpty {
                        Button("Potvrdi uvoz") {
                            guard PlayerProfileStore.shared.profiles.contains(where: { $0.id == player.id }) else { failure = true; return }
                            do {
                                let new = CareerCSV.additions(rows, existing: store.entries)
                                try store.save(store.entries + new)
                                imported = new.count
                                rows = []
                            } catch { failure = true }
                        }.buttonStyle(.borderedProminent).tint(DartPalette.green)
                    }
                }
            }.buttonStyle(.bordered).padding().background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 18))
                .frame(maxWidth: desktopSize(620, mac: 940)).padding()
        }.background { CareerBackground() }
        .navigationTitle("Uvoz iz CSV datoteke")
        .fileExporter(isPresented: $exporting, document: CSVTemplate(), contentType: .commaSeparatedText, defaultFilename: "DartScore") {
            if case .failure = $0 { failure = true }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.commaSeparatedText, .plainText]) { result in
            guard case .success(let url) = result else { failure = true; return }
            rows = []
            errorRow = nil
            imported = 0
            loading = true
            let id = player.id
            Task {
                defer { loading = false }
                do {
                    rows = try await Task.detached {
                        let scoped = url.startAccessingSecurityScopedResource()
                        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                        return try CareerCSV.read(Data(contentsOf: url), player: id)
                    }.value
                } catch let issue as CareerCSV.Invalid { errorRow = issue.row }
                catch { failure = true }
            }
        }
        .alert("Proveri datoteku, profil i pristup podacima.", isPresented: $failure) {}
    }
}
