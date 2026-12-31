import SwiftUI
import Combine

nonisolated enum MatchMode: String, Codable, CaseIterable, Identifiable {
    case cup = "Kup", duel = "Kup duel", cricket = "Cricket", highscore = "Highscore"
    case shanghai = "Shanghai", killer = "Killer", around = "Around the Clock", bobs = "Bob’s 27", checkout = "Checkout Practice"
    var id: String { rawValue }
    var practice: Bool { self == .around || self == .bobs || self == .checkout }
    var competitive: Bool { !practice && self != .cup }
    var title: String { NSLocalizedString(rawValue, comment: "") }
    var icon: String {
        switch self {
        case .cup: "trophy.fill"
        case .duel: "flag.checkered"
        case .cricket: "number.circle.fill"
        case .highscore: "chart.bar.fill"
        case .shanghai: "star.circle.fill"
        case .killer: "bolt.circle.fill"
        case .around: "clock"
        case .bobs: "scope"
        case .checkout: "checkmark.circle"
        }
    }
}

nonisolated struct TargetCount: Codable {
    var attempts = 0
    var hits = 0
    var rate: Double { attempts == 0 ? 0 : Double(hits) / Double(attempts) }
}

nonisolated struct ModePlayer: Codable, Identifiable {
    var id = UUID()
    var name: String
    var profileID: UUID?
    var won = false
    var score = 0
    var darts = 0
    var hits = 0
    var marks = 0
    var singles = 0
    var doubles = 0
    var triples = 0
    var shanghai = false
    var eliminations = 0
    var livesLost = 0
    var killerAt: Int?
    var rounds: [Int] = []
    var fields: [Int: TargetCount] = [:]
    var intended: [Int: TargetCount]?
    var placement: Int?
    var closedFields: Int?
    var attacks: Int?
    var attackHits: Int?
    var elapsedSeconds: Int?

    mutating func noteAim(_ aim: Int?, actual: Int?) {
        guard let aim else { return }
        var count = intended?[aim] ?? TargetCount()
        count.attempts += 1
        if actual == aim { count.hits += 1 }
        if intended == nil { intended = [:] }
        intended?[aim] = count
    }
    var mpr: Double { darts == 0 ? 0 : 3 * Double(marks) / Double(darts) }

    mutating func record(target: Int?, multiplier: Int) {
        darts += 1
        if let target { fields[target, default: TargetCount()].attempts += 1 }
        guard multiplier > 0 else { return }
        hits += 1
        if let target { fields[target, default: TargetCount()].hits += 1 }
        switch multiplier {
        case 1: singles += 1
        case 2: doubles += 1
        case 3: triples += 1
        default: break
        }
    }

    func performance(_ mode: MatchMode) -> Double {
        switch mode {
        case .cricket: mpr
        case .around: Double(darts)
        case .killer: Double(eliminations)
        case .checkout, .duel: won ? 100 : 0
        case .cup: Double(placement ?? 0)
        default: Double(score)
        }
    }
}

nonisolated struct ModeResult: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var mode: MatchMode
    var players: [ModePlayer]
    var tournamentID: UUID?

    var valid: Bool {
        let ids = players.compactMap(\.profileID)
        return (1...32).contains(players.count) && ids.count == Set(ids).count &&
            Set(players.map(\.id)).count == players.count &&
            players.allSatisfy { !$0.name.isEmpty && $0.darts >= 0 && (0...$0.darts).contains($0.hits) }
    }
}

@MainActor
final class ModeResults: ObservableObject {
    static let shared = ModeResults(onCompletion: { result in
        MiniHub.shared.enqueueResult(result, id: result.id, kind: "modeResults")
    })
    private let onCompletion: ((ModeResult) -> Void)?
    @Published private(set) var entries: [ModeResult] = []
    @Published private(set) var syncLimited = false
    @Published private(set) var storageError = false
    private let defaults: UserDefaults
    private let cloud: NSUbiquitousKeyValueStore?
    private let archiveKey = "dart-counter.other.history.v1"
    private let prefix = "dart-counter.other.writer."
    private let writerKey: String
    private var observer: AnyCancellable?
    private var known = Set<UUID>()
    private var localIDs = Set<UUID>()

    private struct Archive: Codable {
        var entries: [ModeResult]
        var localIDs: Set<UUID>
    }

    init(defaults: UserDefaults = .standard, cloud: NSUbiquitousKeyValueStore? = .default,
         onCompletion: ((ModeResult) -> Void)? = nil) {
        self.onCompletion = onCompletion
        self.defaults = defaults
        self.cloud = cloud
        let writer = defaults.string(forKey: prefix) ?? UUID().uuidString
        defaults.set(writer, forKey: prefix)
        writerKey = prefix + writer
        if let data = defaults.data(forKey: archiveKey) {
            guard let saved = try? PropertyListDecoder().decode(Archive.self, from: data) else {
                storageError = true
                return
            }
            entries = saved.entries
            known = Set(entries.map(\.id))
            localIDs = saved.localIDs
        }
        guard let cloud else { return }
        observer = NotificationCenter.default.publisher(for: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: cloud)
            .receive(on: RunLoop.main).sink { [weak self] notice in
                if notice.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int == NSUbiquitousKeyValueStoreQuotaViolationChange {
                    self?.syncLimited = true
                } else { self?.readCloud() }
            }
        readCloud()
        if !localIDs.isEmpty { publish() }
    }

    func add(_ result: ModeResult) {
        let fresh = !known.contains(result.id)
        merge([result])
        if fresh, !storageError, known.contains(result.id) { onCompletion?(result) }
    }

    func merge(_ incoming: [ModeResult], local: Bool = true) {
        guard !storageError else { return }
        let fresh = incoming.filter { $0.valid && known.insert($0.id).inserted }
        guard !fresh.isEmpty else { return }
        if local { localIDs.formUnion(fresh.map(\.id)) }
        entries = (fresh + entries).sorted { $0.date > $1.date }
        do {
            let data = try PropertyListEncoder().encode(Archive(entries: entries, localIDs: localIDs))
            defaults.set(data, forKey: archiveKey)
        } catch { storageError = true; return }
        if local { publish() }
    }

    // Each device owns its stream. Simultaneous offline games cannot replace another device's stream.
    private func readCloud() {
        guard let cloud else { return }
        for (key, value) in cloud.dictionaryRepresentation where key.hasPrefix(prefix) {
            guard let data = value as? Data,
                  let records = Self.unpack(data) else { continue }
            merge(records, local: key == writerKey)
        }
    }

    static func pack(_ records: [ModeResult]) throws -> Data {
        let data = try PropertyListEncoder().encode(records)
        return try (data as NSData).compressed(using: .lzfse) as Data
    }

    static func unpack(_ data: Data) -> [ModeResult]? {
        guard let decoded = try? (data as NSData).decompressed(using: .lzfse) else { return nil }
        return try? PropertyListDecoder().decode([ModeResult].self, from: decoded as Data)
    }

    private func publish() {
        guard let cloud else { return }
        var stream = entries.filter { localIDs.contains($0.id) }
        // Keep the complete archive locally. Leave room for X01 and other iCloud values.
        let otherBytes = cloud.dictionaryRepresentation.reduce(0) { bytes, entry in
            guard entry.key != writerKey else { return bytes }
            return bytes + ((entry.value as? Data)?.count ?? 0) + entry.key.utf8.count
        }
        let budget = min(96 * 1024, 896 * 1024 - otherBytes)
        guard budget > 0 else { syncLimited = true; return }
        var limited = false
        while !stream.isEmpty {
            guard let data = try? Self.pack(stream) else { syncLimited = true; return }
            if data.count <= budget {
                syncLimited = limited
                if cloud.data(forKey: writerKey) != data { cloud.set(data, forKey: writerKey) }
                return
            }
            limited = true
            stream.removeLast(max(1, stream.count / 5))
        }
        syncLimited = true
    }
}

@MainActor
final class ModeTracker {
    var players: [ModePlayer]
    let mode: MatchMode
    private let sink: ModeResults
    private(set) var finished = false

    init(_ mode: MatchMode, names: [String], profiles: [UUID?], sink: ModeResults? = nil) {
        self.mode = mode
        self.sink = sink ?? .shared
        players = names.enumerated().map { i, name in
            ModePlayer(name: name, profileID: profiles.indices.contains(i) ? profiles[i] : nil)
        }
    }

    func finish(winner: Int, scores: [Int]) {
        guard !finished, players.indices.contains(winner), scores.count == players.count else { return }
        finished = true
        for index in players.indices {
            players[index].score = scores[index]
            players[index].won = index == winner
        }
        sink.add(ModeResult(mode: mode, players: players))
    }
}

struct ModeNameField: View {
    let number: Int
    @Binding var name: String
    @Binding var profileID: UUID?
    let used: [UUID?]
    @ObservedObject private var profiles = PlayerProfileStore.shared

    var body: some View {
        HStack {
            TextField("Igrač \(number)", text: Binding(get: { name }, set: { name = $0; profileID = nil }))
            if profileID != nil {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(DartPalette.green)
            }
            Menu {
                Button("Gost") { profileID = nil; name = "" }
                ForEach(profiles.profiles) { profile in
                    Button(profile.name) { name = profile.name; profileID = profile.id }
                        .disabled(used.contains(profile.id) && profileID != profile.id)
                }
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "person.crop.circle")
                    Text(profileID == nil ? "Gost" : "Profil").font(.scoreBody.bold())
                    Image(systemName: "chevron.down").font(.scoreDetail)
                }
                .frame(minHeight: 44)
            }
            .fixedSize(horizontal: true, vertical: false)
        }
    }
}

struct PracticeRound {
    private(set) var player: ModePlayer
    private let started = Date()
    private(set) var number = 1
    private(set) var score = 27
    private(set) var dart = 1
    private var hits = 0
    private(set) var finished = false

    init(player: ModePlayer) { self.player = player }

    mutating func around(_ hit: Bool) -> ModeResult? {
        guard !finished else { return nil }
        player.record(target: number == 21 ? 25 : number, multiplier: hit ? 1 : 0)
        guard hit else { return nil }
        guard number == 21 else { number += 1; return nil }
        finished = true
        player.elapsedSeconds = max(0, Int(Date().timeIntervalSince(started)))
        return ModeResult(mode: .around, players: [player])
    }

    mutating func bobs(_ hit: Bool) -> ModeResult? {
        guard !finished else { return nil }
        player.record(target: number, multiplier: hit ? 2 : 0)
        if hit { hits += 1 }
        guard dart == 3 else { dart += 1; return nil }
        score += hits > 0 ? hits * number * 2 : -(number * 2)
        number += 1
        dart = 1
        hits = 0
        guard number > 20 else { return nil }
        finished = true
        player.score = score
        return ModeResult(mode: .bobs, players: [player])
    }

    static func checkout(player: ModePlayer, target: Int, success: Bool) -> ModeResult {
        var row = player
        row.score = target
        row.won = success
        row.fields[target] = TargetCount(attempts: 1, hits: success ? 1 : 0)
        return ModeResult(mode: .checkout, players: [row])
    }
}
