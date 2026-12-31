import Foundation
import Testing
@testable import Dart_Counter

@MainActor
struct HubReplicaTests {
    let id = UUID()
    var key: String { "profiles/" + id.uuidString }
    func event(_ revision: Int, _ name: String?, kind: String = "profiles") -> [String: Any] {
        let value: Any = name.map { ["name": $0] as Any } ?? NSNull()
        return ["seq": revision, "revision": revision, "id": id.uuidString, "kind": kind, "payload": value]
    }

    @Test func concurrentEdits() throws {
        var r = HubReplica()
        try r.receive([event(1, "A")])
        try r.choose(#require(r.records[key]), .rename("B"))
        let stale = try #require(r.records[key])
        try r.receive([event(2, "C")])
        let conflict = try #require(r.records[key])
        #expect(conflict.conflict)
        #expect(!conflict.canSend)
        #expect(throws: Error.self) { try r.choose(stale, .server) }
        try r.choose(conflict, .local)
        #expect(r.records[key]?.pending?.base == 2)
        #expect(r.records[key]?.pending?.op != stale.pending?.op)
        try r.receive([event(3, "B")])
        #expect(r.records[key]?.pending == nil)
        #expect(r.history.last?.remote == conflict.remote)
    }

    @Test func retryAndRemoval() throws {
        var r = HubReplica()
        let bytes = try HubReplica.canonical(["name": "A"])
        r.observe("profiles", id, bytes)
        let first = try #require(r.records[key])
        let saved = try JSONEncoder().encode(r)
        r = try JSONDecoder().decode(HubReplica.self, from: saved)
        #expect(r.records[key]?.pending?.op == first.pending?.op)
        try r.receive([event(1, "A")])
        try r.choose(#require(r.records[key]), .remove)
        let command = try r.wire(#require(r.records[key]))
        let items = try #require(try JSONSerialization.jsonObject(with: command) as? [[String: Any]])
        #expect(items.first?["payload"] is NSNull)
        try r.receive([event(2, nil)])
        r.observe("profiles", id, bytes)
        #expect(r.records[key]?.value == nil)
        #expect(r.records[key]?.pending == nil)
        r.observe("profiles", id, try HubReplica.canonical(["name": "New"]))
        #expect(r.records[key]?.conflict == true)
        try r.choose(#require(r.records[key]), .server)
        #expect(r.records[key]?.value == nil)
    }

    @Test func firstContactAndTombstone() throws {
        var r = HubReplica()
        try r.receive([event(1, "A"), event(2, nil)])
        r.observe("profiles", id, try HubReplica.canonical(["name": "A"]))
        #expect(r.records[key]?.conflict == true)
        #expect(throws: Error.self) { try r.receive([event(4, "Gap")]) }
        #expect(r.cursor == 2)
    }

    @Test func independentChanges() throws {
        var r = HubReplica()
        let a = try HubReplica.canonical(["name": "A"])
        let b = try HubReplica.canonical(["name": "B"])
        r.observe("profiles", id, a)
        try r.receive([event(1, "A")])
        r.observe("profiles", id, b)
        #expect(r.records[key]?.pending?.base == 1)
        try r.receive([event(2, "C")])
        r.observe("profiles", UUID(), a)
        #expect(r.records.values.filter { $0.canSend }.count == 1)
        #expect(r.records.values.filter { $0.conflict }.count == 1)
    }

    @Test func immutableResult() throws {
        var r = HubReplica()
        try r.receive([event(1, "Final", kind: "matches")])
        r.observe("matches", id, try HubReplica.canonical(["name": "Edited"]))
        let row = try #require(r.records.values.first)
        #expect(row.conflict)
        #expect(throws: Error.self) { try r.choose(row, .local) }
    }
}

@MainActor
struct HubBackupTests {
    @Test func exportSyncedProfileOnly() throws {
        var r = HubReplica()
        let id = UUID()
        let profile = PlayerProfile(id: id, name: "Demo", colorIndex: 0, createdAt: Date(timeIntervalSinceReferenceDate: 123))
        let value = try JSONSerialization.jsonObject(with: JSONEncoder().encode(profile))
        try r.receive([["seq": 1, "revision": 1, "kind": "profiles", "id": id.uuidString, "payload": value]])
        let data = try r.backupData()
        let backup = try PropertyListDecoder().decode(LocalBackup.self, from: data)
        #expect(backup.profiles == [profile])
        try r.choose(#require(r.records.values.first), .remove)
        #expect(throws: Error.self) { try r.backupData() }
    }

    @Test func rejectsDamagedAttachment() throws {
        var r = HubReplica()
        try r.receive([["seq": 1, "revision": 1, "kind": "attachments", "id": UUID().uuidString,
                         "payload": ["bytes": "YQ==", "sha256": "incorrect"]]])
        #expect(throws: Error.self) { try r.backupData() }
    }
}

@MainActor
struct ReplicaImportSafety {
    @Test func preserveUnsentEditDuringImport() throws {
        let id = UUID()
        var replica = HubReplica()
        replica.observe("profiles", id, try HubReplica.canonical(["name": "One"]))
        let before = try #require(replica.records.values.first?.pending)
        replica.observe("profiles", id, try HubReplica.canonical(["name": "Two"]))
        let after = try #require(replica.records.values.first?.pending)
        #expect(before.op == after.op)
        #expect(before.value == after.value)
    }
}
