import SwiftUI

struct WatchRootView: View {
    @ObservedObject var store: WatchGameStore
    @State private var remoteMode = false

    var body: some View {
        if store.players.isEmpty {
            ContentUnavailableView("Nema partije", systemImage: "scope", description: Text("Započni X01 partiju na drugom uređaju."))
                .onTapGesture { store.reload() }
        } else {
            Group {
                if remoteMode {
                    visitEntry
                } else {
                    scoreboard
                }
            }
            .background(WatchPalette.background.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(remoteMode ? "Prikaz" : "Remote", systemImage: remoteMode ? "eye.fill" : "digitalcrown.horizontal.arrow.counterclockwise") {
                        remoteMode.toggle()
                    }
                    .accessibilityLabel(remoteMode ? "Vrati se na prikaz rezultata" : "Otvori daljinski unos")
                }
            }
        }
    }

    private var scoreboard: some View {
        ScrollView {
            VStack(spacing: 8) {
                HStack { Image(systemName: "scope").foregroundStyle(WatchPalette.red); Text("\(store.gameScore)").font(.caption.bold()); Spacer(); Text("PRIKAZ").font(.caption2.bold()).foregroundStyle(.secondary) }
                ForEach(Array(store.players.enumerated()), id: \.element.id) { index, player in
                    HStack {
                        Circle().fill(index == store.activeIndex ? WatchPalette.red : .gray.opacity(0.4)).frame(width: 7, height: 7)
                        Text(player.name).lineLimit(1)
                        Spacer()
                        Text("\(player.score)").font(.title3.bold()).monospacedDigit()
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6)
                    .background(index == store.activeIndex ? WatchPalette.red.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 9))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(player.name), \(player.score), \(index == store.activeIndex ? "na potezu" : "čeka")")
                }
                checkoutCard
                Button("Osveži", systemImage: "arrow.clockwise") { store.reload() }.font(.caption)
            }.padding(.horizontal, 4)
        }
    }

    @ViewBuilder
    private var checkoutCard: some View {
        if let player = store.activePlayer {
            VStack(spacing: 3) {
                HStack {
                    Label("CHECKOUT", systemImage: "flag.checkered").font(.caption2.bold()).foregroundStyle(.secondary)
                    Spacer()
                    if let darts = store.checkoutDarts { Text("\(darts) dart\(darts == 1 ? "" : "s")").font(.caption2).foregroundStyle(.secondary) }
                }
                if let hint = store.checkoutHint {
                    Text(hint)
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(WatchPalette.green)
                        .minimumScaleFactor(0.65)
                        .lineLimit(1)
                } else {
                    Text(player.score == 1 && store.doubleOut ? "BUST — nema izlaza" : "Nema checkout-a")
                        .font(.caption.bold())
                        .foregroundStyle(.secondary)
                }
            }
            .padding(8)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 10))
            .accessibilityElement(children: .combine)
        }
    }

    private var visitEntry: some View {
        ScrollView {
            VStack(spacing: 8) {
                HStack { Text("REMOTE").font(.caption2.bold()).foregroundStyle(.secondary); Spacer(); Text(store.activePlayer?.name ?? "").font(.caption).foregroundStyle(.secondary) }
                Text("\(Int(store.visitTotal))").font(.system(size: 42, weight: .black, design: .rounded)).monospacedDigit()
                    .focusable()
                    .digitalCrownRotation($store.visitTotal, from: 0, through: 180, by: 1, sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
                    .accessibilityLabel("Rezultat runde")
                Picker("Strelice", selection: $store.dartsUsed) {
                    Text("1 dart").tag(1); Text("2 dart").tag(2); Text("3 dart").tag(3)
                }.labelsHidden()
                if store.doubleOut && Int(store.visitTotal) == store.activePlayer?.score {
                    Toggle("Double", isOn: $store.finishedOnDouble).font(.caption)
                }
                WatchPalette.sendStyle(Button("Pošalji") { store.sendVisit() })
                if let status = store.status { Text(status).font(.caption2).foregroundStyle(.secondary) }
            }
        }
    }
}
