#if os(iOS)
import Foundation
import WatchConnectivity

extension Notification.Name {
    static let dartWatchVisitReceived = Notification.Name("dart-counter.watch-visit-received")
}

final class PhoneWatchConnectivity: NSObject, WCSessionDelegate, @unchecked Sendable {
    static let shared = PhoneWatchConnectivity()

    static let gameDataKey = "activeGameData"
    static let gameRemovedKey = "activeGameRemoved"
    static let visitDataKey = "watchVisitData"
    static let gameRequestKey = "requestActiveGame"

    private let session: WCSession?
    private var pendingContext: [String: Any]?

    private override init() {
        session = WCSession.isSupported() ? .default : nil
        super.init()
    }

    func start() {
        guard let session else { return }
        session.delegate = self
        session.activate()
    }

    func sendGame(_ data: Data) {
        sendContext([Self.gameDataKey: data, Self.gameRemovedKey: false])
    }

    func clearGame() {
        sendContext([Self.gameRemovedKey: true])
    }

    private func sendContext(_ context: [String: Any]) {
        guard let session else { return }
        guard session.activationState == .activated else {
            pendingContext = context
            return
        }
        do {
            try session.updateApplicationContext(context)
            pendingContext = nil
            if session.isReachable {
                session.sendMessage(context, replyHandler: nil) { _ in }
            }
            session.transferUserInfo(context)
        } catch {
            pendingContext = context
        }
    }

    private func deliverVisit(from payload: [String: Any]) {
        if payload[Self.gameRequestKey] as? Bool == true {
            if let game = ActiveGameStore.load(), let data = try? JSONEncoder().encode(game) {
                sendGame(data)
            } else {
                clearGame()
            }
            return
        }
        guard let data = payload[Self.visitDataKey] as? Data else { return }
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .dartWatchVisitReceived, object: data)
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard activationState == .activated else { return }
        if let pendingContext { sendContext(pendingContext) }
        else if let game = ActiveGameStore.load(), let data = try? JSONEncoder().encode(game) { sendGame(data) }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { deliverVisit(from: message) }
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) { deliverVisit(from: userInfo) }
    func sessionReachabilityDidChange(_ session: WCSession) {
        guard session.isReachable, let game = ActiveGameStore.load(), let data = try? JSONEncoder().encode(game) else { return }
        sendGame(data)
    }
    func sessionWatchStateDidChange(_ session: WCSession) {
        guard session.isWatchAppInstalled, let game = ActiveGameStore.load(), let data = try? JSONEncoder().encode(game) else { return }
        sendGame(data)
    }
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }
}
#endif
