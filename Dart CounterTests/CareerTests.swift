import Foundation
import Testing
@testable import Dart_Counter

@MainActor
struct CareerTests {
    @Test func archiveRoundTrip() throws {
        let id = UUID()
        var entry = CareerEntry(profileID: id, title: "Open")
        entry.matches = [CareerMatch(opponent: "Alex", score: "3–1")]
        let data = try JSONEncoder().encode(CareerArchive(profileID: id, entries: [entry]))
        let archive = try JSONDecoder().decode(CareerArchive.self, from: data)
        let rows = try archive.merging(into: [], for: id)
        #expect(rows.first?.matches.first?.score == "3–1")
        #expect(try archive.merging(into: rows, for: id).count == 1)
        #expect(throws: CocoaError.self) { try archive.merging(into: [], for: UUID()) }
        let mixed = CareerArchive(profileID: UUID(), entries: [entry])
        #expect(throws: CocoaError.self) { try mixed.merging(into: [], for: mixed.profileID) }
    }

    @Test func localPersistence() throws {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        let store = CareerStore(url: url)
        let entry = CareerEntry(profileID: UUID(), title: "Open", placement: "5–8")
        try store.save([entry])
        #expect(CareerStore(url: url).entries.first?.placement == "5–8")
        try Data("invalid".utf8).write(to: url)
        let broken = CareerStore(url: url)
        #expect(broken.failed)
        #expect(throws: CocoaError.self) { try broken.save([]) }
        #expect(try Data(contentsOf: url) == Data("invalid".utf8))
    }
}

extension CareerTests {
    @Test func cardUsesOnlyCompletedAppearancesForSelectedPlayer() {
        let id = UUID()
        let old = CareerEntry(profileID: id, title: "A", date: .distantPast, achievement: "Silver")
        let recent = CareerEntry(profileID: id, title: "B", achievement: "Gold", matches: [CareerMatch(opponent: "Alex")])
        let planned = CareerEntry(profileID: id, title: "C", status: .planned)
        let other = CareerEntry(profileID: UUID(), title: "D", achievement: "Gold")
        let summary = CareerSummary(rows: [old, planned, other, recent], profileID: id)
        #expect(summary.finished.count == 2)
        #expect(summary.matchCount == 1)
        #expect(summary.highlights.map(\.title) == ["B", "A"])
    }
}

extension CareerTests {
    @Test func trophyRoomPreservesLegacyAndExplicitAwards() throws {
        let id = UUID()
        let legacy = CareerEntry(profileID: id, title: "Open", date: Date(timeIntervalSince1970: 86400), achievement: "MVP")
        let restored = try JSONDecoder().decode(CareerEntry.self, from: JSONEncoder().encode(legacy))
        #expect(restored.distinctions == [.other])
        #expect(restored.seasonName == "1970")
        var current = legacy
        current.season = " 2026/27 "
        current.awards = [.gold, .trophy]
        let copy = try JSONDecoder().decode(CareerEntry.self, from: JSONEncoder().encode(current))
        #expect(copy.distinctions == [.trophy, .gold])
        #expect(copy.seasonName == "2026/27")
        current.status = .planned
        #expect(CareerSummary(rows: [current], profileID: id).highlights.isEmpty)
    }
}

extension CareerTests {
    @Test func seasonRatesExcludeUnknownAndUnplayed() throws {
        let id = UUID()
        var row = CareerEntry(profileID: id, title: "Open", matches: [CareerMatch(opponent: "A", score: "3–1")])
        #expect(CareerTotals([row]).winRate == nil)
        row.matches += [.init(opponent: "B", outcome: .win), .init(opponent: "C", outcome: .draw),
                        .init(opponent: "D", outcome: .walkover), .init(opponent: "E", outcome: .loss)]
        let copy = try JSONDecoder().decode(CareerEntry.self, from: JSONEncoder().encode(row))
        let totals = CareerTotals([copy])
        #expect(totals.winRate == 1.0 / 3.0)
        #expect(totals.matches == 5 && totals.unknown == 1 && totals.walkovers == 1)
    }

    @Test func seasonsGroupChronologicallyAndWeightByMatchCount() {
        let id = UUID()
        let win = CareerMatch(opponent: "A", outcome: .win)
        let loss = CareerMatch(opponent: "B", outcome: .loss)
        let first = CareerEntry(profileID: id, title: "A", date: .distantPast, season: "2025/26", matches: [win])
        let second = CareerEntry(profileID: id, title: "B", season: "2025/26", matches: [loss, .init(opponent: "C", outcome: .loss)])
        let next = CareerEntry(profileID: id, title: "C", date: .distantFuture, season: "2026/27")
        let rows = [next, second, first, CareerEntry(profileID: id, title: "D", status: .planned)]
        let series = CareerTrendPoint.series(rows, season: nil)
        #expect(series.map(\.title) == ["2025/26", "2026/27"])
        #expect(series.first?.totals.winRate == 1.0 / 3.0)
        #expect(CareerTrendPoint.series(rows, season: "2025/26").map(\.title) == ["A", "B"])
    }
}

extension CareerTests {
    @Test func logoAndPrivateAttachment() throws {
        let bytes = try #require(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="))
        let logo = try #require(ProfileImageProcessor.thumbnail(from: bytes, logo: true))
        #expect(logo.starts(with: [137, 80, 78, 71]))
        let profile = PlayerProfile(id: UUID(), name: "Alex", colorIndex: 0, createdAt: Date(), logoData: logo)
        let copy = try JSONDecoder().decode(PlayerProfile.self, from: JSONEncoder().encode(profile))
        #expect(copy.logoData == logo && copy.photoData == nil)
        let file = try CareerAttachment.store(bytes, name: "award.png")
        defer { try? FileManager.default.removeItem(at: file.url) }
        #expect(try Data(contentsOf: file.url) == bytes)
        let row = CareerEntry(profileID: profile.id, title: "Open", attachments: [file])
        #expect(row.portable.attachments == nil)
        let archive = CareerArchive(profileID: profile.id, entries: [row])
        #expect(try archive.merging(into: [], for: profile.id).first?.attachments == nil)
        #expect(throws: CocoaError.self) { try CareerAttachment.store(Data("invalid".utf8), name: "fake.pdf") }
    }
}

#if canImport(UIKit)
import UIKit
extension CareerTests {
    @Test func pdfAttachmentSurvivesLocalRoundTrip() throws {
        let data = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 300, height: 300)).pdfData {
            $0.beginPage()
            NSString(string: "Open").draw(at: .zero, withAttributes: nil)
        }
        let file = try CareerAttachment.store(data, name: "Open.pdf")
        defer { try? FileManager.default.removeItem(at: file.url) }
        let entry = CareerEntry(profileID: UUID(), title: "Open", attachments: [file])
        let copy = try JSONDecoder().decode(CareerEntry.self, from: JSONEncoder().encode(entry))
        let restored = try #require(copy.attachments?.first)
        #expect(restored.kind == .pdf)
        #expect(try Data(contentsOf: restored.url) == data)
    }
}
#endif

import PDFKit

extension CareerTests {
    @Test func sportsCVLimitsDisclosureAndPaginates() throws {
        let player = PlayerProfile(id: UUID(), name: "Petar Petrović", colorIndex: 0, createdAt: Date())
        var entries = (1...25).map { index in
            CareerEntry(profileID: player.id, title: "Open-\(index)", placement: "3", achievement: "Bronze",
                        source: "SecretSource", matches: [CareerMatch(opponent: "PrivateOpponent", outcome: .win)])
        }
        entries.append(CareerEntry(profileID: UUID(), title: "AnotherPlayer"))
        entries.append(CareerEntry(profileID: player.id, title: "FutureGame", status: .planned))
        let data = try #require(CareerCV.render(player: player, entries: entries))
        let pdf = try #require(PDFDocument(data: data))
        #expect(pdf.pageCount > 1)
        let text = try #require(pdf.string)
        #expect(text.contains(player.name))
        #expect(text.contains("Open-25"))
        #expect(text.contains("Bronze"))
        #expect(!text.contains("PrivateOpponent"))
        #expect(!text.contains("SecretSource"))
        #expect(!text.contains("AnotherPlayer"))
        #expect(!text.contains("FutureGame"))
        let empty = try #require(CareerCV.render(player: player, entries: []))
        #expect(PDFDocument(data: empty)?.pageCount == 1)
    }
}

extension CareerTests {
    @Test func csvPreviewAndDuplicateProtection() throws {
        let id = UUID()
        let data = Data(CareerCSV.template.utf8)
        let rows = try CareerCSV.read(data, player: id)
        #expect(rows.first?.title == "Open, Novi Sad")
        #expect(rows.first?.matches.first?.outcome == .win)
        #expect(rows.first?.distinctions == [.trophy, .gold])
        let again = try CareerCSV.read(data, player: id)
        #expect(CareerCSV.additions(again, existing: rows).isEmpty)
        let other = try CareerCSV.read(data, player: UUID())
        #expect(CareerCSV.additions(other, existing: rows).count == 1)
    }

    @Test func csvGroupsMatchesAndRejectsInvalidRows() throws {
        let id = UUID()
        let source = "\u{feff}date;title;opponent;outcome\r\n2026-02-01;\"Čačak \"\"Open\"\"\";A;win\r\n2026-02-01;\"Čačak \"\"Open\"\"\";B;loss\r\n"
        let rows = try CareerCSV.read(Data(source.utf8), player: id)
        #expect(rows.count == 1)
        #expect(rows.first?.matches.count == 2)
        #expect(rows.first?.title == "Čačak \"Open\"")
        for invalid in ["2026-02-30;Test;A;win", "2026-01-01;Test;B;bad", "2026-02-01;\"oops"] {
            #expect(throws: CareerCSV.Invalid.self) { try CareerCSV.read(Data((source + invalid).utf8), player: id) }
        }
    }
}

import CoreImage
extension CareerTests {
    @Test func resultQRImageAndLinkValidation() throws {
        let url = "https://example.com/results/42"
        let qr = try #require(CIFilter(name: "CIQRCodeGenerator"))
        qr.setValue(Data(url.utf8), forKey: "inputMessage")
        let code = try #require(qr.outputImage).transformed(by: .init(scaleX: 10, y: 10))
        let background = CIImage(color: .white).cropped(to: code.extent.insetBy(dx: -60, dy: -60))
        let data = try #require(CIContext().pngRepresentation(of: code.composited(over: background), format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB()))
        #expect(try ResultQR.decode(data).contains(url))
        #expect(ResultQR.link("file:///private/document") == nil)
        #expect(ResultQR.link("https://name@example.com") == nil)
    }

    @Test func backupChecksMediaAndVersion() throws {
        let file = CareerAttachment(id: UUID(), name: "a.pdf", kind: .pdf)
        let row = CareerEntry(profileID: UUID(), title: "Cup", attachments: [file])
        var backup = LocalBackup(profiles: [], matches: [], career: [row], attachments: [:], cards: [:], settings: UsabilityPreferences())
        #expect(throws: CocoaError.self) { try backup.validate() }
        backup.attachments[file.id.uuidString] = Data([1,2,3])
        let copy = try PropertyListDecoder().decode(LocalBackup.self, from: PropertyListEncoder().encode(backup))
        try copy.validate()
        #expect(copy.career.first?.attachments == [file])
        backup.version = 99
        #expect(throws: CocoaError.self) { try backup.validate() }
    }
}
