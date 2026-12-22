import Foundation
import Combine
import WatchKit
@preconcurrency import WatchConnectivity

private struct CloudEnvelope: Codable { let modifiedAt: Date; let data: Data }
private enum WatchGameType: Int, Codable { case threeOhOne = 301, fiveOhOne = 501, sevenOhOne = 701 }
struct WatchPlayer: Codable, Identifiable {
    let id: UUID
    let name: String
    let score: Int
    let legs: Int
    let sets: Int?
}
private struct WatchSavedGame: Codable {
    let gameType: WatchGameType
    let doubleOut: Bool
    let players: [WatchPlayer]
    let activePlayerIndex: Int
}
private struct WatchVisit: Codable {
    let id: UUID
    let activePlayerID: UUID
    let total: Int
    let dartsUsed: Int
    let finishedOnDouble: Bool
    let createdAt: Date
}

@MainActor
final class WatchGameStore: NSObject, ObservableObject, WCSessionDelegate {
    @Published private(set) var players: [WatchPlayer] = []
    @Published private(set) var activeIndex = 0
    @Published private(set) var gameScore = 501
    @Published private(set) var doubleOut = true
    @Published var visitTotal = 0.0
    @Published var dartsUsed = 3
    @Published var finishedOnDouble = false
    @Published var status: String?

    private let cloud = NSUbiquitousKeyValueStore.default
    private let activeKey = "dart-counter.active-game.v1"
    private let visitKey = "dart-counter.watch-visit.v1"
    private var observer: AnyCancellable?
    private let session: WCSession?

    override init() {
        session = WCSession.isSupported() ? .default : nil
        super.init()
        observer = NotificationCenter.default.publisher(for: NSUbiquitousKeyValueStore.didChangeExternallyNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.reload() }
        session?.delegate = self
        session?.activate()
        _ = cloud.synchronize()
        reload()
    }

    var activePlayer: WatchPlayer? { players.indices.contains(activeIndex) ? players[activeIndex] : nil }

    var checkoutHint: String? {
        guard let score = activePlayer?.score else { return nil }
        return WatchCheckoutTable.suggestion(for: score, doubleOut: doubleOut)
    }

    var checkoutDarts: Int? {
        checkoutHint?.split(separator: "·").count
    }

    func reload() {
        let context = session?.receivedApplicationContext ?? [:]
        if context["activeGameRemoved"] as? Bool == true {
            players = []
            status = String(localized: "Nema aktivne partije")
            return
        }
        if let data = context["activeGameData"] as? Data,
           apply(gameData: data) { return }
        guard let wrapped = cloud.data(forKey: activeKey),
              let envelope = try? JSONDecoder().decode(CloudEnvelope.self, from: wrapped),
              let saved = try? JSONDecoder().decode(WatchSavedGame.self, from: envelope.data),
              saved.players.indices.contains(saved.activePlayerIndex) else {
            players = []; status = String(localized: "Nema aktivne partije"); return
        }
        players = saved.players
        activeIndex = saved.activePlayerIndex
        gameScore = saved.gameType.rawValue
        doubleOut = saved.doubleOut
        status = nil
    }

    func refresh() {
        _ = cloud.synchronize()
        requestGame()
        reload()
    }

    private func requestGame() {
        guard let session, session.activationState == .activated else { return }
        let request: [String: Any] = ["requestActiveGame": true]
        if session.isReachable {
            session.sendMessage(request, replyHandler: nil) { [weak session] _ in
                session?.transferUserInfo(request)
            }
        } else {
            session.transferUserInfo(request)
        }
    }

    @discardableResult
    private func apply(gameData: Data) -> Bool {
        guard let saved = try? JSONDecoder().decode(WatchSavedGame.self, from: gameData),
              saved.players.indices.contains(saved.activePlayerIndex) else { return false }
        players = saved.players
        activeIndex = saved.activePlayerIndex
        gameScore = saved.gameType.rawValue
        doubleOut = saved.doubleOut
        status = nil
        return true
    }

    func sendVisit() {
        guard let player = activePlayer else { return }
        let total = Int(visitTotal)
        guard (0...180).contains(total) else { status = String(localized: "Rezultat 0–180"); WKInterfaceDevice.current().play(.failure); return }
        let visit = WatchVisit(id: UUID(), activePlayerID: player.id, total: total, dartsUsed: dartsUsed, finishedOnDouble: finishedOnDouble, createdAt: Date())
        guard let data = try? JSONEncoder().encode(visit),
              let wrapped = try? JSONEncoder().encode(CloudEnvelope(modifiedAt: Date(), data: data)) else { return }
        let payload: [String: Any] = ["watchVisitData": data]
        if let session, session.activationState == .activated {
            if session.isReachable {
                session.sendMessage(payload, replyHandler: nil) { [weak session] _ in
                    session?.transferUserInfo(payload)
                }
            } else {
                session.transferUserInfo(payload)
            }
        }
        cloud.set(wrapped, forKey: visitKey)
        _ = cloud.synchronize()
        status = String(localized: "Poslato: \(total)")
        visitTotal = 0; dartsUsed = 3; finishedOnDouble = false
        WKInterfaceDevice.current().play(.success)
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else { return }
        let context = session.receivedApplicationContext
        Task { @MainActor [weak self] in
            self?.receive(context: context)
            self?.requestGame()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        Task { @MainActor [weak self] in self?.receive(context: applicationContext) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        Task { @MainActor [weak self] in self?.receive(context: message) }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        Task { @MainActor [weak self] in self?.receive(context: userInfo) }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        guard session.isReachable else { return }
        let context = session.receivedApplicationContext
        Task { @MainActor [weak self] in
            self?.receive(context: context)
            self?.requestGame()
        }
    }

    private func receive(context: [String: Any]) {
        if context["activeGameRemoved"] as? Bool == true {
            players = []
            status = String(localized: "Nema aktivne partije")
        } else if let data = context["activeGameData"] as? Data {
            _ = apply(gameData: data)
        }
    }
}

private enum WatchCheckoutTable {
    private struct Option {
        let value: Int
        let label: String
    }

    private static let finishes = makeFinishes()

    static func suggestion(for score: Int, doubleOut: Bool) -> String? {
        if !doubleOut { return score > 0 && score <= 180 ? "\(score)" : nil }
        guard score > 1, score <= 170 else { return nil }
        return finishes[score]
    }

    private static func makeFinishes() -> [Int: String] {
        let doubles = stride(from: 20, through: 1, by: -1).map { Option(value: $0 * 2, label: "D\($0)") } +
            [Option(value: 50, label: "Bull")]
        let setup = stride(from: 20, through: 1, by: -1).map { Option(value: $0 * 3, label: "T\($0)") } +
            [Option(value: 50, label: "Bull"), Option(value: 25, label: "25")] +
            stride(from: 20, through: 1, by: -1).map { Option(value: $0, label: "S\($0)") } +
            stride(from: 20, through: 1, by: -1).map { Option(value: $0 * 2, label: "D\($0)") }

        var result: [Int: String] = [:]
        for score in 2...170 {
            if let finish = doubles.first(where: { $0.value == score }) {
                result[score] = finish.label
                continue
            }
            for finish in doubles {
                if let first = setup.first(where: { $0.value + finish.value == score }) {
                    result[score] = "\(first.label) · \(finish.label)"
                    break
                }
            }
            if result[score] != nil { continue }
            outer: for finish in doubles {
                for first in setup {
                    if let second = setup.first(where: { first.value + $0.value + finish.value == score }) {
                        result[score] = "\(first.label) · \(second.label) · \(finish.label)"
                        break outer
                    }
                }
            }
        }
        return result
    }
}
