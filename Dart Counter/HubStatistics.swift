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
    let targets: [Target]
    var id: String { mode + "/" + player }
    var displayName: String {
        name + (player.hasPrefix("name/") ? " · gost" : " · " + String(player.prefix(6)))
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
                Section(mode) {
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
    var body: some View {
        List {
            Section(report.mode) {
                LabeledContent("Partije", value: String(report.count))
                ForEach(report.metrics.keys.sorted(), id: \.self) { key in
                    if let value = report.metrics[key] {
                        LabeledContent(key, value: value.formatted(.number.precision(.fractionLength(0...2))))
                    }
                }
            }
            if !report.history.isEmpty {
                Section("Trend · \(report.trend) · \(report.history.count)") {
                    Chart(Array(report.history.indices), id: \.self) { index in
                        LineMark(x: .value("Partija", index + 1), y: .value(report.trend, report.history[index]))
                            .symbol(.circle)
                    }
                    .frame(height: 190)
                }
            }
            if !report.targets.isEmpty {
                Section("Pogoci po polju") {
                    ForEach(report.targets, id: \.target) { cell in
                        LabeledContent(cell.target == "25" && report.mode != "Checkout Practice" ? "Bull" : cell.target,
                                       value: "\(cell.hits) / \(cell.attempts)")
                        ProgressView(value: Double(cell.hits), total: Double(cell.attempts))
                    }
                }
            }
        }
        .navigationTitle(report.displayName)
    }
}
