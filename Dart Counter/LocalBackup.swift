import SwiftUI
import UniformTypeIdentifiers

struct LocalBackup: Codable {
    var version = 1
    var profiles: [PlayerProfile]
    var matches: [MatchRecord]
    var career: [CareerEntry]
    var attachments: [String: Data]
    var cards: [String: [String: String]]
    var settings: UsabilityPreferences
    var setup: SetupPreferences?
    var game: SavedGame?
    var cup: CupTournament?
    var modeResults: [ModeResult]?

    static let fields = ["nickname", "club", "country"]
    static func capture() throws -> Self {
        let store = CareerStore.shared
        guard !store.failed else { throw CocoaError(.fileReadCorruptFile) }
        let players = PlayerProfileStore.shared.profiles
        var media: [String: Data] = [:]
        for file in store.entries.flatMap({ $0.attachments ?? [] }) {
            media[file.id.uuidString] = try Data(contentsOf: file.url, options: .mappedIfSafe)
        }
        var cards: [String: [String:String]] = [:]
        for id in Set(players.map(\.id) + store.entries.map(\.profileID)) {
            for field in fields {
                cards[id.uuidString, default: [:]][field] = UserDefaults.standard.string(forKey: "career.card.\(id.uuidString).\(field)")
            }
        }
        return Self(profiles: players, matches: MatchHistoryStore.shared.matches, career: store.entries,
                    attachments: media, cards: cards, settings: UsabilitySettingsStore.shared.preferences,
                    setup: SetupPreferencesStore.load(), game: ActiveGameStore.load(), cup: CupTournamentStore.shared.tournament,
                    modeResults: ModeResults.shared.entries)
    }

    func validate() throws {
        let files = career.flatMap { $0.attachments ?? [] }
        guard modeResults?.allSatisfy(\.valid) != false, version == 1, career.allSatisfy(\.valid),
              Set(career.map(\.id)).count == career.count,
              Set(profiles.map(\.id)).count == profiles.count,
              Set(matches.map(\.id)).count == matches.count,
              Set(files.map { $0.id.uuidString }) == Set(attachments.keys),
              files.count == attachments.count,
              profiles.allSatisfy({ !$0.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
              Set(profiles.map { $0.name.lowercased() }).count == profiles.count
        else { throw CocoaError(.fileReadCorruptFile) }
        if let game {
            guard (1...4).contains(game.players.count), game.players.indices.contains(game.activePlayerIndex),
                  game.players.indices.contains(game.legStarterIndex ?? 0),
                  game.players.indices.contains(game.winnerIndex ?? 0), game.darts.count <= 3
            else { throw CocoaError(.fileReadCorruptFile) }
        }
        if let cup {
            guard !cup.rounds.isEmpty, cup.rounds.last?.count == 1,
                  cup.rounds.allSatisfy({ !$0.isEmpty }) else { throw CocoaError(.fileReadCorruptFile) }
        }
    }

    func restore() throws {
        try validate()
        let store = CareerStore.shared
        let people = PlayerProfileStore.shared
        let missing = profiles.filter { profile in !people.profiles.contains { $0.id == profile.id } }
        guard !store.failed, missing.allSatisfy({ people.canUseName($0.name) }) else { throw CocoaError(.fileWriteFileExists) }
        var merged = store.entries
        var created: [CareerAttachment] = []
        do {
            for var row in career {
                let index = merged.firstIndex { $0.id == row.id }
                if let index, merged[index].profileID != row.profileID { throw CocoaError(.fileReadCorruptFile) }
                var files = index.flatMap { merged[$0].attachments } ?? []
                for file in row.attachments ?? [] {
                    guard let bytes = attachments[file.id.uuidString] else { throw CocoaError(.fileReadCorruptFile) }
                    if files.contains(where: { $0.name == file.name && (try? Data(contentsOf: $0.url)) == bytes }) { continue }
                    let fresh = try CareerAttachment.store(bytes, name: file.name)
                    created.append(fresh)
                    files.append(fresh)
                }
                if let index { merged[index].attachments = files }
                else { row.attachments = files; merged.append(row) }
            }
            try store.save(merged)
        } catch {
            for file in created { try? FileManager.default.removeItem(at: file.url) }
            throw error
        }
        for profile in missing { people.importProfile(profile) }
        for (key, values) in cards {
            guard let id = UUID(uuidString: key) else { continue }
            for field in Self.fields {
                let name = "career.card.\(id.uuidString).\(field)"
                if UserDefaults.standard.object(forKey: name) == nil, let value = values[field] {
                    UserDefaults.standard.set(value, forKey: name)
                }
            }
        }
        MatchHistoryStore.shared.importRecords(matches)
        if let modeResults { ModeResults.shared.merge(modeResults) }
        UsabilitySettingsStore.shared.preferences = settings
        if let setup { SetupPreferencesStore.save(setup) }
        if let game, ActiveGameStore.load() == nil {
            ActiveGameStore.save(game)
            NotificationCenter.default.post(name: .dartICloudDataDidChange, object: nil, userInfo: ["key": "dart-counter.active-game.v1"])
        }
        if let cup, CupTournamentStore.shared.tournament == nil {
            let key = "dart-counter.cup.v1"
            ICloudSync.shared.save(try JSONEncoder().encode(cup), forKey: key)
            NotificationCenter.default.post(name: .dartICloudDataDidChange, object: nil, userInfo: ["key": key])
        }
    }
}

private nonisolated struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.propertyList] }
    let data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct BackupSection: View {
    @State private var file: BackupDocument?
    @State private var pending: LocalBackup?
    @State private var exporting = false
    @State private var importing = false
    @State private var confirm = false
    @State private var failed = false
    @State private var restored = false

    var body: some View {
        Section("Rezervna kopija") {
            Button("Sačuvaj kopiju", systemImage: "externaldrive") {
                do {
                    let encoder = PropertyListEncoder()
                    encoder.outputFormat = .binary
                    file = BackupDocument(data: try encoder.encode(LocalBackup.capture()))
                    exporting = true
                } catch { failed = true }
            }
            Button("Vrati iz kopije", systemImage: "arrow.counterclockwise") { importing = true }
            Text("Kopija sadrži profile, istoriju, karijere, priloge, podešavanja, sačuvani meč i kup. Datoteka nije šifrovana. Čuvaj je na sigurnom mestu.").font(.scoreNote)
        }
        .fileExporter(isPresented: $exporting, document: file, contentType: .propertyList, defaultFilename: "DartScore-Backup") {
            if case .failure = $0 { failed = true }
            file = nil
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.propertyList]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                let archive = try PropertyListDecoder().decode(LocalBackup.self, from: Data(contentsOf: url))
                try archive.validate()
                pending = archive
                confirm = true
            } catch { failed = true }
        }
        .alert("Vrati iz kopije", isPresented: $confirm, presenting: pending) { archive in
            Button("Vrati iz kopije") {
                do { try archive.restore(); restored = true } catch { failed = true }
                pending = nil
            }
            Button("Otkaži", role: .cancel) { pending = nil }
        } message: { archive in
            Text("Profili: \(archive.profiles.count) · Nastupi: \(archive.career.count) · Mečevi: \(archive.matches.count)\nPostojeći zapisi ostaju. Podešavanja će biti zamenjena. Obnovljeni podaci podležu postojećoj sinhronizaciji aplikacije.")
        }
        .alert("Proveri kopiju, priloge i moguća ponovljena imena profila.", isPresented: $failed) {}
        .alert("Kopija je vraćena.", isPresented: $restored) {}
    }
}
