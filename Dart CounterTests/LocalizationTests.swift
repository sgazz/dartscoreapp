import Foundation
import Testing
@testable import Dart_Counter

struct LocalizationTests {
    @Test func packagedTranslations() throws {
        for language in ["sr", "en"] {
            let url = try #require(Bundle.main.url(forResource: language, withExtension: "lproj"))
            let bundle = try #require(Bundle(url: url))
            func translated(_ key: String, table: String? = nil) -> String {
                bundle.localizedString(forKey: key, value: nil, table: table)
            }
            let sr = language == "sr"
            #expect(translated("Tražim MiniHub…") == (sr ? "Tražim MiniHub…" : "Finding MiniHub…"))
            #expect(translated("hub.avg") == (sr ? "Prosek" : "Average"))
            #expect(translated("Closed targets") == (sr ? "Zatvorena polja" : "Closed targets"))
            #expect(translated("training.around.title") == (sr ? "OKO SATA" : "AROUND THE CLOCK"))
            let summary = String(format: translated("%lld mečeva · %lld pobeda"), Int64(2), Int64(1))
            #expect(summary == (sr ? "Mečevi: 2 · Pobede: 1" : "Matches: 2 · Wins: 1"))
            for key in ["NSLocalNetworkUsageDescription", "NSCameraUsageDescription"] {
                #expect(translated(key, table: "InfoPlist") != key)
            }
        }
    }
}
