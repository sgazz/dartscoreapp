import Foundation
import Testing
@testable import Dart_Counter

@MainActor
struct HubRefreshTests {
    @Test func distinctConsents() {
        let scope = MiniHub.consentScope(server: "a", name: "b", account: "c")
        #expect(scope == MiniHub.consentScope(server: "a", name: "b", account: "c"))
        #expect(scope != MiniHub.consentScope(server: "z", name: "b", account: "c"))
        #expect(scope != MiniHub.consentScope(server: "a", name: "z", account: "c"))
        #expect(scope != MiniHub.consentScope(server: "a", name: "b", account: "z"))
    }

    @Test func readStats() throws {
        let json = #"{"mode":"Checkout Practice","player":"name/test","name":"test","count":1,"metrics":{"Success %":100},"trend":"success","history":[100],"targets":[{"target":"170","hits":1,"attempts":1}]}"#
        let item = try JSONDecoder().decode(HubReport.self, from: Data(json.utf8))
        #expect(item.targets.first?.target == "170")
        #expect(item.metrics["Success %"] == 100)
    }

    @Test func packagedRefreshConfiguration() {
        #if os(iOS)
        let info = Bundle.main.infoDictionary
        #expect((info?["BGTaskSchedulerPermittedIdentifiers"] as? [String])?.contains(MiniHub.refreshID) == true)
        #expect((info?["UIBackgroundModes"] as? [String])?.contains("fetch") == true)
        #endif
    }
}

@MainActor
struct FutureResultTests {
    @Test func completionOnlyOnceAndNeverOnMerge() throws {
        let suite = "hub.synthetic." + UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        var sent: [UUID] = []
        let store = ModeResults(defaults: defaults, cloud: nil, onCompletion: { sent.append($0.id) })
        let old = ModeResult(mode: .killer, players: [ModePlayer(name: "Old")])
        store.merge([old], local: false)
        store.add(old)
        let imported = ModeResult(mode: .duel, players: [ModePlayer(name: "Imported")])
        store.merge([imported])
        #expect(sent.isEmpty)
        for mode in MatchMode.allCases {
            let result = ModeResult(mode: mode, players: [ModePlayer(name: "New")])
            store.add(result)
            store.add(result)
        }
        #expect(sent.count == MatchMode.allCases.count)
        #expect(Set(sent).count == sent.count)
        let restored = ModeResults(defaults: defaults, cloud: nil, onCompletion: { sent.append($0.id) })
        #expect(restored.entries.count == sent.count + 2)
    }
}
