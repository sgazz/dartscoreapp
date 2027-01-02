import SwiftUI
import Charts

struct HubReport: Decodable, Identifiable {
    struct Target: Decodable {
        let target: String
        let hits, attempts: Int
    }
    let mode, player, name, trend: String
    let count: Int
    let metrics: [String: Double]
    let history: [Double]
    let heat: [Int: Int]?
    func counts(ring: Int) -> [Int: Int] {
        (heat ?? [:]).filter { key, count in
            let n = key / 4, m = key % 4
            return count > 0 && count <= 1_000_000_000 &&
                ((key == 1 && ring == 0) ||
                 (((1...20).contains(n) && (1...3).contains(m) || n == 25 && (1...2).contains(m))
                  && (ring == 0 || m == ring)))
        }
    }
    let targets: [Target]
    var id: String { mode + "/" + player }
    var displayName: String {
        name + (player.hasPrefix("name/") ? " · " + String(localized: "Gost") : " · " + String(player.prefix(6)))
    }
}

struct HubStatistics: View {
    @ObservedObject var hub: MiniHub
    @State private var days = 0
    @State private var reports: [HubReport] = []
    @State private var error = ""
    @State private var loading = false
    @State private var refresh = 0

    var body: some View {
        List {
            Picker("Period", selection: $days) {
                Text("Sve vreme").tag(0)
                ForEach([7,30,90,365], id: \.self) { Text("\($0) dana").tag($0) }
            }
            Button("Osveži") { refresh += 1 }
            if loading { ProgressView() }
            else if !error.isEmpty { Text(error).foregroundStyle(.orange) }
            else if reports.isEmpty { Text("Nema završenih igara na MiniHubu za ovaj period.") }
            ForEach(Set(reports.map(\.mode)).sorted(), id: \.self) { mode in
                Section(NSLocalizedString(mode, comment: "")) {
                    ForEach(reports.filter { $0.mode == mode }) { report in
                        NavigationLink {
                            HubBreakdown(report: report)
                        } label: {
                            LabeledContent(report.displayName, value: String(report.count))
                        }
                    }
                }
            }
        }
        .navigationTitle("MiniHub statistika")
        .task(id: "\(days)/\(refresh)") {
            loading = true
            error = ""
            reports = []
            do {
                let rows = try await hub.statistics(days: days)
                try Task.checkCancellation()
                reports = rows
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
            if !Task.isCancelled { loading = false }
        }
    }
}

private struct HubBreakdown: View {
    let report: HubReport
    @State private var ring = 0
    @State private var showMap = false
    var body: some View {
        List {
            if isTablet && report.mode == "X01" {
                Picker("Statistika", selection: $showMap) {
                    Text("Statistika").tag(false)
                    Text("Mapa pogodaka").tag(true)
                }.matchPicker()
            }
            if !showMap {
                Section(NSLocalizedString(report.mode, comment: "")) {
                    LabeledContent("Partije", value: String(report.count))
                    ForEach(report.metrics.keys.sorted(), id: \.self) { key in
                        if let value = report.metrics[key] {
                            let formatted = key.hasSuffix(" %")
                                ? (value / 100).formatted(.percent.precision(.fractionLength(0...2)))
                                : value.formatted(.number.precision(.fractionLength(0...2)))
                            LabeledContent(NSLocalizedString(key, comment: ""), value: formatted)
                        }
                    }
                }
            }
            if report.mode == "X01" && (!isTablet || showMap) {
                Section {
                    Picker("Prsten", selection: $ring) {
                        Text("Sve").tag(0)
                        Text("Single").tag(1)
                        Text("Double").tag(2)
                        Text("Triple").tag(3)
                    }.pickerStyle(.segmented)
                    let counts = report.counts(ring: ring)
                    if ring != 0 && counts.isEmpty {
                        Text("Nema zabeleženih pogodaka za izabrani prsten.")
                    } else {
                        BoardAnalytics(hits: counts)
                    }
                } header: {
                    if !isTablet { Text("Mapa pogodaka") }
                }
            }
            if !showMap && !report.history.isEmpty {
                Section("Trend · \(NSLocalizedString("hub." + report.trend, value: report.trend, comment: "")) · \(report.history.count)") {
                    Chart(Array(report.history.indices), id: \.self) { index in
                        LineMark(x: .value("Partija", index + 1), y: .value(NSLocalizedString("hub." + report.trend, value: report.trend, comment: ""), report.history[index]))
                            .symbol(.circle)
                    }
                    .frame(height: 190)
                }
            }
            if !showMap && !report.targets.isEmpty {
                Section("Uspešnost po cilju") {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 8)], spacing: 8) {
                        ForEach(report.targets, id: \.target) { cell in
                            let rate = Double(cell.hits) / Double(max(cell.attempts, 1))
                            let color: Color = rate >= 0.7 ? .green : rate >= 0.4 ? .orange : .red
                            VStack(spacing: 4) {
                                Text(cell.target == "25" && report.mode != "Checkout Practice" ? "Bull" : cell.target)
                                    .font(.headline)
                                Text(rate, format: .percent.precision(.fractionLength(0)).rounded(rule: .down))
                                    .font(.title3.bold())
                                Text("\(cell.hits) / \(cell.attempts)").font(.caption)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(color.opacity(0.21), in: RoundedRectangle(cornerRadius: 12))
                            .accessibilityElement(children: .combine)
                        }
                    }
                    Text("Crveno ispod 40% · narandžasto 40–69% · zeleno od 70%")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .matchPresentation()
        .navigationTitle(report.displayName)
    }
}
