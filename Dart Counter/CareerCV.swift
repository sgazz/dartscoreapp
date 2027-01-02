import SwiftUI
import PDFKit
import UniformTypeIdentifiers
import CoreText
import ImageIO

struct CareerCVScreen: View {
    let player: PlayerProfile
    @State private var file: CVFile?
    @State private var saving = false
    @State private var failed = false
    @State private var generated = false

    var body: some View {
        VStack(spacing: 12) {
            if let file {
                if isTablet {
                    TabletCV(data: file.data)
                } else {
                    CVPreview(data: file.data)
                }
                Text("CV sadrži završene nastupe, bez imena protivnika i priloga.")
                    .font(.caption).multilineTextAlignment(.center)
                ViewThatFits(in: .horizontal) {
                    HStack { actions(file) }.fixedSize()
                    VStack { actions(file) }
                }.buttonStyle(.bordered).tint(DartPalette.cream)
            } else if generated {
                Text("PDF nije moguće napraviti.")
            } else {
                ProgressView()
            }
        }
        .padding().background { CareerBackground() }
        .navigationTitle("Sportski CV")
        .task(id: player.id) {
            if let data = CareerCV.render(player: player, entries: CareerStore.shared.entries) {
                file = CVFile(data: data)
            }
            generated = true
        }
        .fileExporter(isPresented: $saving, document: file, contentType: .pdf, defaultFilename: "DartScore-CV") {
            if case .failure = $0 { failed = true }
        }
        .alert("PDF nije moguće sačuvati.", isPresented: $failed) {}
    }

    @ViewBuilder private func actions(_ file: CVFile) -> some View {
        Button("Sačuvaj PDF", systemImage: "arrow.down.doc") { saving = true }
        ShareLink(item: file, preview: SharePreview(player.name)) {
            Label("Podeli PDF", systemImage: "square.and.arrow.up")
        }
    }
}

private struct TabletCV: View {
    let data: Data
    @State private var page = 0

    var body: some View {
        if let document = PDFDocument(data: data), let sheet = document.page(at: page) {
            GeometryReader { proxy in
                let size = CGSize(width: proxy.size.width * 2, height: proxy.size.height * 2)
                let thumbnail = sheet.thumbnail(of: size, for: .mediaBox)
                #if os(macOS)
                Image(nsImage: thumbnail)
                    .resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
                #else
                Image(uiImage: thumbnail)
                    .resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel(Text(verbatim: sheet.string ?? "PDF"))
                #endif
            }
            if document.pageCount > 1 {
                Stepper(value: $page, in: 0...(document.pageCount - 1)) {
                    Text(verbatim: "\(page + 1) / \(document.pageCount)").monospacedDigit()
                }.frame(maxWidth: 280)
            }
        }
    }
}

private nonisolated struct CVFile: FileDocument, Transferable {
    let data: Data
    static var readableContentTypes: [UTType] { [.pdf] }
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .pdf) { $0.data }.suggestedFileName("DartScore-CV.pdf")
    }
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

#if os(macOS)
private struct CVPreview: NSViewRepresentable {
    let data: Data
    func makeNSView(context: Context) -> PDFView { previewView(data) }
    func updateNSView(_ view: PDFView, context: Context) {}
}
#else
private struct CVPreview: UIViewRepresentable {
    let data: Data
    func makeUIView(context: Context) -> PDFView { previewView(data) }
    func updateUIView(_ view: PDFView, context: Context) {}
}
#endif

private func previewView(_ data: Data) -> PDFView {
    let view = PDFView()
    view.document = PDFDocument(data: data)
    view.displayMode = .singlePageContinuous
    view.autoScales = true
    return view
}

enum CareerCV {
    static func render(player: PlayerProfile, entries: [CareerEntry], defaults: UserDefaults = .standard) -> Data? {
        let rows = CareerSummary(rows: entries, profileID: player.id).finished
        let totals = CareerTotals(rows)
        let prefix = "career.card.\(player.id.uuidString)."
        let details = ["nickname", "club", "country"].compactMap { defaults.string(forKey: prefix + $0) }
            .filter { !$0.isEmpty }.joined(separator: "   /   ")
        let buffer = NSMutableData()
        var page = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let consumer = CGDataConsumer(data: buffer),
              let ctx = CGContext(consumer: consumer, mediaBox: &page, nil) else { return nil }
        let ink = CGColor(red: 0.06, green: 0.10, blue: 0.14, alpha: 1)
        let green = CGColor(red: 0, green: 0.40, blue: 0.30, alpha: 1)
        let white = CGColor(gray: 1, alpha: 1)
        let muted = CGColor(gray: 0.32, alpha: 1)
        let gold = CGColor(red: 0.97, green: 0.80, blue: 0.46, alpha: 1)
        var number = 0
        var y: CGFloat = 0

        func fill(_ x: CGFloat, _ top: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: CGColor) {
            ctx.setFillColor(color)
            ctx.fill(CGRect(x: x, y: 842 - top - height, width: width, height: height))
        }

        func lines(_ value: String, width: CGFloat, size: CGFloat, bold: Bool, color: CGColor) -> [CTLine] {
            let font = CTFontCreateWithName((bold ? "HelveticaNeue-Bold" : "HelveticaNeue") as CFString, size, nil)
            let text = NSAttributedString(string: value.components(separatedBy: .newlines).joined(separator: " "), attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
            ])
            let setter = CTTypesetterCreateWithAttributedString(text)
            var start = 0
            var result: [CTLine] = []
            while start < text.length {
                let count = max(1, CTTypesetterSuggestLineBreak(setter, start, Double(width)))
                result.append(CTTypesetterCreateLine(setter, CFRange(location: start, length: count)))
                start += count
            }
            return result
        }

        func draw(_ line: CTLine, _ x: CGFloat, _ baseline: CGFloat) {
            ctx.textMatrix = .identity
            ctx.textPosition = CGPoint(x: x, y: 842 - baseline)
            CTLineDraw(line, ctx)
        }

        func label(_ value: String, _ x: CGFloat, _ baseline: CGFloat, _ width: CGFloat,
                   _ size: CGFloat, _ color: CGColor, _ bold: Bool = false) {
            var fontSize = size
            var chunks = lines(value, width: width, size: fontSize, bold: bold, color: color)
            while chunks.count > 1 && fontSize > 8 {
                fontSize -= 1
                chunks = lines(value, width: width, size: fontSize, bold: bold, color: color)
            }
            if let first = chunks.first { draw(first, x, baseline) }
        }

        func image(_ bytes: Data?, x: CGFloat) {
            guard let bytes, let source = CGImageSourceCreateWithData(bytes as CFData, nil),
                  let picture = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 320
                  ] as CFDictionary) else { return }
            let scale = 70 / CGFloat(max(picture.width, picture.height))
            let w = CGFloat(picture.width) * scale, h = CGFloat(picture.height) * scale
            ctx.draw(picture, in: CGRect(x: x + (70 - w)/2, y: 771 - h/2, width: w, height: h))
        }

        func begin() {
            if number > 0 { ctx.endPDFPage() }
            number += 1
            ctx.beginPDFPage(nil)
            let first = number == 1
            let height: CGFloat = first ? 142 : 72
            fill(0, 0, 595, height, ink)
            fill(0, height, 430, 4, green)
            fill(430, height, 165, 4, CGColor(red: 0.86, green: 0.10, blue: 0.20, alpha: 1))
            let x: CGFloat = first && player.photoData != nil ? 130 : 40
            let width = (first && player.logoData != nil ? 470 : 555) - x
            label(String(localized: "Sportski CV").uppercased(), x, first ? 46 : 24, width, 10, gold, true)
            label(player.name, x, first ? 80 : 52, width, first ? 26 : 18, white, true)
            if first {
                image(player.photoData, x: 40)
                image(player.logoData, x: 485)
                label(details, x, 105, width, 12, white)
            }
            fill(40, 795, 515, 1, green)
            label("DartScore Ultima", 40, 816, 120, 10, ink, true)
            label(String(localized: "Podaci koje je uneo igrač"), 180, 816, 300, 9, muted)
            label(String(number), 520, 816, 34, 10, ink, true)
            y = height + 30
        }

        begin()
        let rate = totals.winRate?.formatted(.percent.precision(.fractionLength(0...1))) ?? "—"
        let metrics = [(String(localized: "Nastupi"), String(totals.events)),
                       (String(localized: "Mečevi"), String(totals.matches)),
                       (String(localized: "Procenat pobeda"), rate),
                       (String(localized: "Priznanja"), String(totals.awards))]
        for (index, item) in metrics.enumerated() {
            let x = 40 + CGFloat(index) * 130
            fill(x, y, 124, 64, CGColor(gray: 0.95, alpha: 1))
            label(item.1, x + 10, y + 29, 105, 21, green, true)
            label(item.0, x + 10, y + 49, 105, 10, ink)
        }
        y += 85
        label([String(localized: "Pobede") + " \(totals.wins)", String(localized: "Porazi") + " \(totals.losses)",
               String(localized: "Nerešeni mečevi") + " \(totals.draws)",
               String(localized: "Mečevi sa poznatim ishodom") + " \(totals.wins + totals.losses + totals.draws)"]
            .joined(separator: "    ·    "), 40, y, 515, 10, muted)
        y += 34
        label(String(localized: "Rezultati takmičenja"), 40, y, 515, 17, ink, true)
        y += 15
        if rows.isEmpty { label(String(localized: "Nema završenih nastupa."), 40, y + 20, 515, 12, muted) }
        for row in rows {
            let awards = row.distinctions.map { award in
                switch award {
                case .gold: String(localized: "Zlatna medalja")
                case .silver: String(localized: "Srebrna medalja")
                case .bronze: String(localized: "Bronzana medalja")
                case .trophy: String(localized: "Trofej")
                case .other: String(localized: "Posebno priznanje")
                }
            }
            let info = [row.location, row.discipline, row.category].filter { !$0.isEmpty }.joined(separator: " · ")
            let outcome = [row.placement.isEmpty ? "" : String(localized: "Plasman") + " " + row.placement,
                           awards.joined(separator: ", "), row.achievement].filter { !$0.isEmpty }.joined(separator: " · ")
            let event = CareerTotals([row])
            let results = event.winRate.map { _ in
                "\(String(localized: "Pobede")) \(event.wins)   ·   \(String(localized: "Porazi")) \(event.losses)   ·   \(String(localized: "Nerešeni mečevi")) \(event.draws)"
            } ?? ""
            let block = lines(row.title, width: 394, size: 13, bold: true, color: ink)
                + lines(info, width: 394, size: 11, bold: false, color: muted)
                + lines(outcome, width: 394, size: 11, bold: true, color: green)
                + lines(results, width: 394, size: 10, bold: false, color: muted)
            let required = max(58, CGFloat(block.count) * 17 + 22)
            if y + min(required, 670) > 782 { begin() }
            fill(40, y, 515, 0.6, CGColor(gray: 0.78, alpha: 1))
            label(row.date.formatted(date: .abbreviated, time: .omitted), 40, y + 21, 108, 11, ink, true)
            label(row.seasonName, 40, y + 38, 108, 10, muted)
            let start = y
            y += 21
            for line in block {
                if y > 780 { begin(); y += 14 }
                draw(line, 161, y)
                y += 17
            }
            y = max(y + 3, start + 54)
        }
        ctx.endPDFPage()
        ctx.closePDF()
        return buffer as Data
    }
}
