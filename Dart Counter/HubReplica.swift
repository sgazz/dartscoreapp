import Foundation
import CryptoKit

// This file has no dependency on the app stores or the iCloud bridge.
struct HubReplica: Codable {
    struct Edit: Codable {
        let op: UUID
        let base: Int
        let value: Data?
    }
    struct Record: Codable, Identifiable {
        let kind: String
        let uuid: UUID
        var id: String { kind + "/" + uuid.uuidString }
        var revision = 0
        var remote: Data?
        var pending: Edit?
        var sourceHash: Data?
        var conflict: Bool { pending.map { $0.base != revision } ?? false }
        var immutable: Bool { kind == "matches" || kind == "modeResults" }
        var value: Data? {
            if let pending { return pending.value }
            return remote
        }
        var canSend: Bool { pending != nil && !conflict }
        func label(_ data: Data?) -> String {
            guard let data else { return String(localized: "Obrisano") }
            let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            return (object?["name"] as? String ?? NSLocalizedString("hub." + kind, value: kind, comment: "")) + " · " + String(data.count) + " B"
        }
    }
    var cursor = 0
    var records: [String: Record] = [:]
    var history: [Record] = []

    static func canonical(_ value: Any) throws -> Data {
        guard value is [String: Any] else { throw URLError(.cannotParseResponse) }
        return try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys, .withoutEscapingSlashes])
    }

    mutating func observe(_ kind: String, _ id: UUID, _ bytes: Data) {
        var row = records[kind + "/" + id.uuidString] ?? Record(kind: kind, uuid: id)
        let hash = Data(SHA256.hash(data: bytes))
        guard row.pending == nil, row.sourceHash != hash else { return }
        // Only advance the base when the previous local source was also the remote head.
        let aligned = (row.revision == 0 || row.remote != nil) && row.remote.map { Data(SHA256.hash(data: $0)) } == row.sourceHash
        if bytes == row.remote {
            row.pending = nil
        } else {
            let base = aligned && (!row.immutable || row.revision == 0)
                ? row.revision : -1
            row.pending = Edit(op: UUID(), base: base, value: bytes)
        }
        row.sourceHash = hash
        records[row.id] = row
    }

    mutating func receive(_ page: [[String: Any]]) throws {
        for item in page {
            guard let seq = item["seq"] as? Int, seq == cursor + 1,
                  let kind = item["kind"] as? String, let raw = item["id"] as? String,
                  let id = UUID(uuidString: raw), let revision = item["revision"] as? Int,
                  let payload = item["payload"] else { throw URLError(.cannotParseResponse) }
            var row = records[kind + "/" + id.uuidString] ?? Record(kind: kind, uuid: id)
            guard revision == row.revision + 1 else { throw URLError(.cannotParseResponse) }
            let bytes = payload is NSNull ? nil : try Self.canonical(payload)
            if row.conflict { history.append(row) }
            row.remote = bytes
            row.revision = revision
            if let edit = row.pending, edit.value == bytes { row.pending = nil }
            records[row.id] = row
            cursor = seq
        }
    }

    enum Choice { case server, local, remove, rename(String) }
    mutating func choose(_ expected: Record, _ choice: Choice) throws {
        guard var row = records[expected.id], row.revision == expected.revision,
              row.pending?.op == expected.pending?.op else { throw URLError(.cannotWriteToFile) }
        let data: Data?
        switch choice {
        case .server: data = row.remote
        case .local: data = row.value
        case .remove: data = nil
        case .rename(let input):
            let name = input.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !row.conflict, row.kind == "profiles", !name.isEmpty, name.count <= 80,
                  let bytes = row.value,
                  var object = try JSONSerialization.jsonObject(with: bytes) as? [String: Any]
            else { throw URLError(.cannotParseResponse) }
            object["name"] = name
            data = try Self.canonical(object)
        }
        guard !(row.immutable && row.revision > 0 && data != nil && data != row.remote)
        else { throw URLError(.cannotWriteToFile) }
        history.append(row)
        row.pending = data == row.remote ? nil : Edit(op: UUID(), base: row.revision, value: data)
        records[row.id] = row
    }

    func wire(_ row: Record) throws -> Data {
        guard row.canSend, let edit = row.pending else { throw URLError(.cannotWriteToFile) }
        let payload: Any = try edit.value.map { try JSONSerialization.jsonObject(with: $0) } ?? NSNull()
        let body: [String: Any] = ["op": edit.op.uuidString, "kind": row.kind,
            "id": row.uuid.uuidString, "base": edit.base, "payload": payload]
        return try JSONSerialization.data(withJSONObject: [body])
    }
}

extension HubReplica {
    func backupData() throws -> Data {
        let error = CocoaError(.fileReadCorruptFile)
        guard !records.values.contains(where: { $0.pending != nil }) else { throw error }
        var result = LocalBackup(profiles: [], matches: [], career: [], attachments: [:],
                                 cards: [:], settings: UsabilityPreferences(), modeResults: [])
        var singletons = Set<String>()
        for row in records.values.sorted(by: { $0.id < $1.id }) {
            guard let data = row.remote else { continue }
            let decoder = JSONDecoder()
            if ["setup", "settings", "game", "cup"].contains(row.kind) {
                guard singletons.insert(row.kind).inserted else { throw error }
            }
            switch row.kind {
            case "profiles":
                let profile = try decoder.decode(PlayerProfile.self, from: data)
                guard row.uuid == profile.id else { throw error }
                result.profiles.append(profile)
            case "matches":
                let match = try decoder.decode(MatchRecord.self, from: data)
                guard row.uuid == match.id, (1...4).contains(match.players.count) else { throw error }
                result.matches.append(match)
            case "career":
                let entry = try decoder.decode(CareerEntry.self, from: data)
                guard row.uuid == entry.id else { throw error }
                result.career.append(entry)
            case "modeResults":
                let entry = try decoder.decode(ModeResult.self, from: data)
                guard row.uuid == entry.id else { throw error }
                result.modeResults?.append(entry)
            case "attachments":
                struct Media: Decodable { let bytes: Data; let sha256: String }
                let media = try decoder.decode(Media.self, from: data)
                let digest = SHA256.hash(data: media.bytes).map { String(format: "%02x", $0) }.joined()
                guard media.sha256 == digest else { throw error }
                result.attachments[row.uuid.uuidString] = media.bytes
            case "cards":
                result.cards[row.uuid.uuidString] = try decoder.decode([String: String].self, from: data)
            case "setup": result.setup = try decoder.decode(SetupPreferences.self, from: data)
            case "settings": result.settings = try decoder.decode(UsabilityPreferences.self, from: data)
            case "game": result.game = try decoder.decode(SavedGame.self, from: data)
            case "cup": result.cup = try decoder.decode(CupTournament.self, from: data)
            default: throw error
            }
        }
        try result.validate()
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(result)
    }
}
