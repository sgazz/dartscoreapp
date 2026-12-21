import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#endif

struct PDFMatchExport: Transferable, @unchecked Sendable {
    let match: MatchRecord
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .pdf) { item in
            let url = try await MainActor.run { try MatchExporter.pdf(for: item.match) }
            return SentTransferredFile(url)
        }
    }
}

struct CSVMatchExport: Transferable, @unchecked Sendable {
    let match: MatchRecord
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { item in
            let url = try await MainActor.run { try MatchExporter.csv(for: item.match) }
            return SentTransferredFile(url)
        }
    }
}

struct ImageMatchExport: Transferable, @unchecked Sendable {
    let match: MatchRecord
    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .png) { item in
            let url = try await MainActor.run { try MatchExporter.image(for: item.match) }
            return SentTransferredFile(url)
        }
    }
}

@MainActor
enum MatchExporter {
    static func pdf(for match: MatchRecord) throws -> URL {
        let url = temporaryURL(match: match, extension: "pdf")
        let content = MatchPDFView(match: match).frame(width: 595, height: 842)
        let renderer = ImageRenderer(content: content)
        renderer.scale = 2
        renderer.render { size, draw in
            var mediaBox = CGRect(origin: .zero, size: size)
            guard let context = CGContext(url as CFURL, mediaBox: &mediaBox, nil) else { return }
            context.beginPDFPage(nil)
            draw(context)
            context.endPDFPage()
            context.closePDF()
        }
        guard FileManager.default.fileExists(atPath: url.path) else { throw ExportError.creationFailed }
        return url
    }

    static func csv(for match: MatchRecord) throws -> URL {
        let url = temporaryURL(match: match, extension: "csv")
        let header = "Igrač,Status,Setovi,Legovi,Prosek,First 9,Checkout %,Najbolja runda,100+,140+,180,Najveći checkout,Bačene strelice"
        let rows = match.players.map { player in
            [
                csvField(player.name), match.effectiveStatus.rawValue,
                "\(player.sets ?? 0)", "\(player.legs)", String(format: "%.2f", player.average),
                String(format: "%.2f", player.firstNineAverage ?? 0), String(format: "%.1f", player.checkoutPercentage ?? 0),
                "\(player.bestVisit)", "\(player.tonPlus ?? 0)", "\(player.tonFortyPlus ?? 0)",
                "\(player.maximums ?? 0)", "\(player.highestCheckout ?? 0)", "\(player.dartsThrown)"
            ].joined(separator: ",")
        }
        try ([header] + rows).joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    static func image(for match: MatchRecord) throws -> URL {
        let url = temporaryURL(match: match, extension: "png")
        let renderer = ImageRenderer(content: MatchShareCard(match: match).frame(width: 1200, height: 630))
        renderer.scale = 2
        #if os(macOS)
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let data = bitmap.representation(using: .png, properties: [:]) else { throw ExportError.creationFailed }
        #else
        guard let data = renderer.uiImage?.pngData() else { throw ExportError.creationFailed }
        #endif
        try data.write(to: url, options: .atomic)
        return url
    }

    private static func temporaryURL(match: MatchRecord, extension ext: String) -> URL {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd-HHmm"
        let name = "Dart-Counter-\(formatter.string(from: match.playedAt))-\(match.id.uuidString.prefix(6)).\(ext)"
        return FileManager.default.temporaryDirectory.appendingPathComponent(name)
    }

    private static func csvField(_ value: String) -> String { "\"\(value.replacingOccurrences(of: "\"", with: "\"\""))\"" }
    enum ExportError: Error { case creationFailed }
}

private struct MatchPDFView: View {
    let match: MatchRecord
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack {
                Image(systemName: "scope").font(.system(size: 42, weight: .bold)).foregroundStyle(.red)
                VStack(alignment: .leading) {
                    Text("DART COUNTER").font(.system(size: 28, weight: .black, design: .rounded))
                    Text("Zapisnik meča").foregroundStyle(.secondary)
                }
                Spacer()
                Text(match.playedAt.formatted(date: .abbreviated, time: .shortened)).font(.caption)
            }
            Divider()
            HStack {
                ExportMetric(title: "IGRA", value: "\(match.gameScore)")
                ExportMetric(title: "PRAVILO", value: match.doubleOut ? "Double out" : "Straight out")
                ExportMetric(title: "FORMAT", value: "\(match.legsToWin)L / \(match.setsToWin ?? 1)S")
                ExportMetric(title: "ISHOD", value: match.effectiveStatus == .completed ? match.winnerName : "Prekinuta")
            }
            ForEach(match.players) { player in
                VStack(alignment: .leading, spacing: 12) {
                    HStack { Text(player.name).font(.title2.bold()); Spacer(); Text("\(player.sets ?? 0) set · \(player.legs) leg").font(.headline) }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4), spacing: 12) {
                        ExportMetric(title: "PROSEK", value: String(format: "%.1f", player.average))
                        ExportMetric(title: "FIRST 9", value: String(format: "%.1f", player.firstNineAverage ?? 0))
                        ExportMetric(title: "CHECKOUT", value: String(format: "%.0f%%", player.checkoutPercentage ?? 0))
                        ExportMetric(title: "NAJBOLJE", value: "\(player.bestVisit)")
                        ExportMetric(title: "100+", value: "\(player.tonPlus ?? 0)")
                        ExportMetric(title: "140+", value: "\(player.tonFortyPlus ?? 0)")
                        ExportMetric(title: "180", value: "\(player.maximums ?? 0)")
                        ExportMetric(title: "MAX CO", value: "\(player.highestCheckout ?? 0)")
                    }
                }
                .padding(18).background(Color.gray.opacity(0.1), in: RoundedRectangle(cornerRadius: 16))
            }
            Spacer()
            Text("Generisano u aplikaciji Dart Counter").font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity)
        }
        .padding(42).background(Color.white).foregroundStyle(Color.black)
    }
}

private struct MatchShareCard: View {
    let match: MatchRecord
    var body: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.04, green: 0.05, blue: 0.06), Color(red: 0.22, green: 0.03, blue: 0.05)], startPoint: .topLeading, endPoint: .bottomTrailing)
            VStack(alignment: .leading, spacing: 28) {
                HStack { Label("DART COUNTER", systemImage: "scope").font(.system(size: 34, weight: .black)); Spacer(); Text("\(match.gameScore) · \(match.doubleOut ? "DOUBLE OUT" : "STRAIGHT OUT")").foregroundStyle(.red) }
                Text(match.effectiveStatus == .completed ? "POBEDNIK: \(match.winnerName)" : "PREKINUTA PARTIJA").font(.system(size: 48, weight: .black, design: .rounded))
                HStack(spacing: 20) {
                    ForEach(match.players) { player in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(player.name).font(.title.bold()).lineLimit(1)
                            Text("\(player.sets ?? 0) SET · \(player.legs) LEG").font(.headline).foregroundStyle(.secondary)
                            Text("AVG \(player.average, specifier: "%.1f")").font(.system(size: 32, weight: .black, design: .rounded))
                            Text("180: \(player.maximums ?? 0)   MAX CO: \(player.highestCheckout ?? 0)").foregroundStyle(.secondary)
                        }.padding(22).frame(maxWidth: .infinity, alignment: .leading).background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 18))
                    }
                }
                Spacer()
            }.padding(52).foregroundStyle(.white)
        }
    }
}

private struct ExportMetric: View {
    let title: String
    let value: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption2.bold()).foregroundStyle(.secondary)
            Text(value).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
