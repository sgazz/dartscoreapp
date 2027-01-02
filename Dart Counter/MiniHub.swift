import SwiftUI
import UniformTypeIdentifiers
import Combine
import Security
#if os(iOS)
import BackgroundTasks
#endif
import CryptoKit

// Separate credentials by server and account. Never copy secrets to iCloud.
private enum HubSecret {
    static func key(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "DartCounter.MiniHub",
         kSecAttrAccount as String: account]
    }

    static func save(_ token: String?, for account: String) throws {
        var item = key(account)
        guard let token else { SecItemDelete(item as CFDictionary); return }
        let update = SecItemUpdate(item as CFDictionary, [kSecValueData as String: Data(token.utf8)] as CFDictionary)
        if update == errSecSuccess { return }
        guard update == errSecItemNotFound else { throw URLError(.cannotWriteToFile) }
        item[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        item[kSecValueData as String] = Data(token.utf8)
        guard SecItemAdd(item as CFDictionary, nil) == errSecSuccess else { throw URLError(.cannotCreateFile) }
    }

    static func read(_ account: String) -> String? {
        var item = key(account)
        item[kSecReturnData as String] = true
        var data: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &data) == errSecSuccess, let bytes = data as? Data else { return nil }
        return String(data: bytes, encoding: .utf8)
    }
}

@MainActor
final class MiniHub: ObservableObject {
    static let shared = MiniHub()
    @Published var server = UserDefaults.standard.string(forKey: "hub.server") ?? ""
    @Published var name = UserDefaults.standard.string(forKey: "hub.name") ?? ""
    @Published var connected = false
    @Published var status = ""
    @Published var displays: [String] = []
    @Published var busy = false
    @Published var safeMargin = 3
    @Published var sizePercent = 100
    @Published var showBoard = true
    @Published var showRoute = true
    @Published var tvClock = false
    @Published var tvHeat = false
    @Published var tvSound = false
    @Published var tvAnimation = true
    @Published var mode = "checkout"
    @Published var language = Locale.current.language.languageCode?.identifier == "sr" ? "sr" : "en"
    @Published private(set) var searching = false
    @Published private(set) var reachable = false
    private let discovery = HubDiscovery()
    private var nextSearch: Task<Void, Never>?
    private var canRestore: Bool {
        let defaults = UserDefaults.standard
        return !server.isEmpty && !name.isEmpty &&
            defaults.string(forKey: "hub.server") == server && defaults.string(forKey: "hub.name") == name &&
            !defaults.bool(forKey: "hub.signedOut." + credential) && HubSecret.read(credential) != nil
    }
    var connectionLabel: String {
        if searching { return String(localized: "Tražim MiniHub…") }
        if connected && reachable { return "MiniHub ✓" }
        if reachable { return String(localized: "Prijava") }
        return String(localized: "Bez veze")
    }

    func discover() {
        guard !connected, !busy, !searching else { return }
        nextSearch?.cancel()
        searching = true
        status = ""
        let original = server
        discovery.search { [weak self] candidate in
            guard let self else { return }
            self.searching = false
            guard !self.busy, !self.connected, self.server == original else { return }
            guard let candidate else {
                self.reachable = false
                self.status = [String(localized: "Proveri Wi-Fi i dozvolu za lokalnu mrežu."), self.discovery.failure]
                    .compactMap { $0 }.joined(separator: "\n")
                if self.server.isEmpty && self.foreground {
                    self.nextSearch = Task { [weak self] in
                        try? await Task.sleep(for: .seconds(60))
                        guard !Task.isCancelled, let self, self.foreground, self.server.isEmpty else { return }
                        self.discover()
                    }
                }
                return
            }
            UserDefaults.standard.set(true, forKey: "hub.privateCA." + candidate)
            self.server = candidate
            self.reachable = true
            self.status = String(localized: "MiniHub pronađen")
            if self.canRestore { Task { await self.activate() } }
        }
    }

    func prepareTV(_ raw: String, verified: @escaping @MainActor (String) -> Void) {
        guard !busy, !connected, let address = HubLAN.pairingOrigin(raw),
              server.isEmpty || server == address || server == address + "/",
              let digits = HubLAN.code(raw, server: address) else {
            status = String(localized: "Proveri da li je QR kod sa ovog MiniHub servera.")
            return
        }
        discovery.stop()
        nextSearch?.cancel()
        searching = false
        perform {
            try await self.discovery.verify(address)
            if self.server.isEmpty { self.server = address }
            UserDefaults.standard.set(true, forKey: "hub.privateCA." + self.server)
            self.reachable = true
            verified(digits)
        }
    }

    func activate() async {
        foreground = true
        guard !busy else { return }
        guard !server.isEmpty else { discover(); return }
        let wasConnected = connected
        if hasConsent {
            await resumeSync(background: false)
        }
        if !connected && !hasConsent && canRestore {
            busy = true
            defer { busy = false }
            do {
                try await login("", register: false, restoring: true)
                reconnectDelay = 20
                status = outcome
            } catch { status = error.localizedDescription }
        }
        if wasConnected && connected && !busy && sender == nil {
            busy = true
            defer { busy = false }
            do { try await reloadDisplays(); reconnectDelay = 20 }
            catch { status = error.localizedDescription }
        }
    }


    func checkWhileVisible() async {
        guard foreground, connected, !busy, sender == nil else { return }
        do { try await test() }
        catch { if !Task.isCancelled { status = error.localizedDescription } }
    }

    func scan(_ raw: String, game: GameStore?, failure: @escaping @MainActor () -> Void) {
        guard !busy, connected, HubLAN.code(raw, server: server) != nil else {
            status = busy ? String(localized: "Pokušaj ponovo.") : String(localized: "Proveri da li je QR kod sa ovog MiniHub servera.")
            failure()
            return
        }
        perform {
            do { try await self.pair(raw, game: game) }
            catch { failure(); throw error }
        }
    }

    private var credential: String { server + "|" + name }
    private var sessionID = ""
    private var access = ""
    private var mirror = UUID()
    private var sequence = 0
    private var pending: Data?
    private var sender: Task<Void, Never>?
    private let session = URLSession(configuration: .ephemeral, delegate: HubRedirectPolicy(), delegateQueue: nil)
    private let pinnedSession = URLSession(configuration: .ephemeral, delegate: HubRedirectPolicy(localOnly: true), delegateQueue: nil)
    private var refreshing: Task<Void, Error>?

    @Published private(set) var replica = HubReplica()
    var queueCount: Int { replica.records.values.filter { $0.pending != nil }.count }
    var conflictCount: Int { replica.records.values.filter { $0.conflict }.count }
    private var outcome: String {
        if conflictCount > 0 { return String(localized: "Konflikti za pregled") + " · " + String(conflictCount) }
        if queueCount > 0 { return String(localized: "Na čekanju") + " · " + String(queueCount) }
        return String(localized: "Uspešno")
    }
    @Published var lastSync: Date?
    @Published var automatic = false
    private var syncTask: Task<Void, Never>?
    private var reconnect: Task<Void, Never>?
    private var reconnectDelay = 20
    var hasConsent: Bool { UserDefaults.standard.string(forKey: Self.optIn) != nil }
    private var foreground = true
    private var accountID = ""
    private var replicaFile: URL?
    private enum SyncFailure: Error { case stale }

    private func replicaURL(_ accountID: String) throws -> URL {
        guard UUID(uuidString: accountID) != nil else { throw URLError(.userAuthenticationRequired) }
        let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let key = SHA256.hash(data: Data((server + "|" + accountID).utf8)).map { String(format: "%02x", $0) }.joined()
        var folder = root.appendingPathComponent("MiniHub-v2", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        var flags = URLResourceValues()
        flags.isExcludedFromBackup = true
        try folder.setResourceValues(flags)
        return folder.appendingPathComponent(key + ".json")
    }

    private func loadReplica(_ file: URL) throws -> HubReplica {
        FileManager.default.fileExists(atPath: file.path)
            ? try JSONDecoder().decode(HubReplica.self, from: Data(contentsOf: file)) : HubReplica()
    }

    private func openReplica() throws {
        let file = try replicaURL(accountID)
        replica = try loadReplica(file)
        replicaFile = file
        shareResults = UserDefaults.standard.string(forKey: Self.resultsOptIn) == consentKey
    }

    private static let resultsOptIn = "hub.futureResults.v1"
    @Published private(set) var shareResults = false

    func setSharing(_ enabled: Bool) {
        shareResults = enabled && automatic && connected
        if shareResults {
            UserDefaults.standard.set(consentKey, forKey: Self.resultsOptIn)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.resultsOptIn)
        }
    }

    // Called only at completion, never from a history reload, cloud merge or restore.
    func enqueueResult<T: Encodable>(_ item: T, id: UUID, kind: String) {
        let defaults = UserDefaults.standard
        guard let scope = defaults.string(forKey: Self.resultsOptIn),
              defaults.string(forKey: Self.optIn) == scope,
              let uid = defaults.string(forKey: "hub.account." + credential),
              Self.consentScope(server: server, name: name, account: uid) == scope else { return }
        do {
            let bytes = try JSONEncoder().encode(item)
            let data = try HubReplica.canonical(JSONSerialization.jsonObject(with: bytes))
            if connected {
                guard accountID == uid else { throw URLError(.userAuthenticationRequired) }
                var next = replica
                next.observe(kind, id, data)
                try persist(next)
            } else {
                // A cold offline launch has no network session. Keep this queue out of the UI.
                let file = try replicaURL(uid)
                var next = try loadReplica(file)
                next.observe(kind, id, data)
                try JSONEncoder().encode(next).write(to: file, options: .atomic)
            }
        } catch { status = error.localizedDescription }
    }

    private func persist(_ next: HubReplica) throws {
        guard connected, let file = replicaFile else { throw URLError(.userAuthenticationRequired) }
        try JSONEncoder().encode(next).write(to: file, options: .atomic)
        replica = next
    }

    func resolve(_ row: HubReplica.Record, _ choice: HubReplica.Choice) throws {
        var next = replica
        try next.choose(row, choice)
        try persist(next)
    }

    // Read only on explicit request. Never call LocalBackup.restore or write into app stores.
    func copyLocal(_ archive: LocalBackup) throws {
        guard queueCount == 0 else { throw URLError(.cannotWriteToFile) }
        guard let account = UUID(uuidString: accountID) else { throw URLError(.userAuthenticationRequired) }
        try archive.validate()
        var next = replica
        func add<T: Encodable>(_ kind: String, _ item: T, id: UUID? = nil) throws {
            let bytes = try JSONEncoder().encode(item)
            guard let object = try JSONSerialization.jsonObject(with: bytes) as? [String: Any]
            else { throw URLError(.cannotParseResponse) }
            let actual = id ?? (object["id"] as? String).flatMap(UUID.init(uuidString:))
            // RFC 4122 UUIDv5, matching scripts/migrate.py singleton IDs.
            var namespace = account.uuid
            let prefix = withUnsafeBytes(of: &namespace) { Data($0) }
            var hash = Array(Insecure.SHA1.hash(data: prefix + Data(kind.utf8)))
            hash[6] = (hash[6] & 15) | 80
            hash[8] = (hash[8] & 63) | 128
            let fallback = hash.withUnsafeBytes { UUID(uuid: $0.loadUnaligned(as: uuid_t.self)) }
            next.observe(kind, actual ?? fallback, try HubReplica.canonical(object))
        }
        for p in archive.profiles { try add("profiles", p, id: p.id) }
        for m in archive.matches { try add("matches", m, id: m.id) }
        for m in archive.modeResults ?? [] { try add("modeResults", m, id: m.id) }
        for c in archive.career { try add("career", c, id: c.id) }
        for (raw, card) in archive.cards {
            guard let id = UUID(uuidString: raw) else { throw URLError(.cannotParseResponse) }
            try add("cards", card, id: id)
        }
        for (raw, data) in archive.attachments {
            guard let id = UUID(uuidString: raw) else { throw URLError(.cannotParseResponse) }
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            try add("attachments", ["bytes": data.base64EncodedString(), "sha256": digest], id: id)
        }
        try add("settings", archive.settings)
        if let value = archive.setup { try add("setup", value) }
        if let value = archive.game { try add("game", value) }
        if let value = archive.cup { try add("cup", value) }
        try persist(next)
    }

    private func pull() async throws {
        while true {
            try Task.checkCancellation()
            let data = try await request("sync", query: [URLQueryItem(name: "after", value: String(replica.cursor))])
            guard let page = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { throw URLError(.cannotParseResponse) }
            if !page.isEmpty {
                var next = replica
                try next.receive(page)
                try persist(next)
            }
            if page.count < 100 { break }
        }
    }

    func sync() async throws {
        guard connected, replicaFile != nil else { throw URLError(.userAuthenticationRequired) }
        try await pull()
        var failure: Error?
        for row in replica.records.values.filter({ $0.canSend }) {
            try Task.checkCancellation()
            do {
                _ = try await request("sync", "POST", replica.wire(row))
            } catch SyncFailure.stale {
                // Pull the winning revision below. Other IDs remain independent.
            } catch let error as URLError where error.code == .badServerResponse {
                failure = error
            }
        }
        try await pull()
        if let failure { throw failure }
        lastSync = Date()
    }

    static let refreshID = "Gazza.Dart-Counter.minihub.refresh"
    private static let optIn = "hub.background.v1"
    @Published var schedulingError = ""
    private var consentKey: String {
        Self.consentScope(server: server, name: name, account: accountID)
    }

    static func consentScope(server: String, name: String, account: String) -> String {
        let scope = [server, name, account].map { String($0.utf8.count) + ":" + $0 }.joined()
        return SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func schedule(_ enabled: Bool) {
        reconnect?.cancel()
        reconnect = nil
        syncTask?.cancel()
        syncTask = nil
        automatic = enabled && connected && replicaFile != nil
        if automatic {
            UserDefaults.standard.set(consentKey, forKey: Self.optIn)
            startLoop()
        } else {
            setSharing(false)
            UserDefaults.standard.removeObject(forKey: Self.optIn)
        }
        planRefresh()
    }

    private func planRefresh() {
        schedulingError = ""
        #if os(iOS)
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshID)
        guard UserDefaults.standard.string(forKey: Self.optIn) != nil else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshID)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        do { try BGTaskScheduler.shared.submit(request) }
        catch { schedulingError = error.localizedDescription }
        #endif
    }

    func enterBackground() {
        #if os(iOS)
        foreground = false
        nextSearch?.cancel()
        discovery.stop()
        searching = false
        reconnect?.cancel()
        reconnect = nil
        syncTask?.cancel()
        syncTask = nil
        planRefresh()
        #endif
    }

    private func retryLater() {
        guard foreground, (hasConsent || canRestore), reconnect == nil else { return }
        reconnect = Task {
            try? await Task.sleep(for: .seconds(reconnectDelay))
            guard !Task.isCancelled else { return }
            reconnect = nil
            reconnectDelay = min(reconnectDelay * 2, 300)
            await activate()
        }
    }

    func resumeSync(background: Bool) async {
        if !background { foreground = true }
        guard !UserDefaults.standard.bool(forKey: "hub.signedOut." + credential),
              let consent = UserDefaults.standard.string(forKey: Self.optIn) else { return }
        if background { planRefresh() }
        guard !busy else {
            if !background { retryLater() }
            return
        }
        busy = true
        defer { busy = false }
        do {
            if !connected {
                accountID = UserDefaults.standard.string(forKey: "hub.account." + credential) ?? ""
                guard consent == consentKey, UUID(uuidString: accountID) != nil else { return }
                try await login("", register: false, restoring: true)
            }
            guard consent == consentKey, replicaFile != nil else { return }
            automatic = true
            reconnectDelay = 20
            if background {
                try await sync()
                status = outcome
            } else if foreground {
                startLoop()
            }
        } catch {
            status = error.localizedDescription
            if !background { retryLater() }
        }
    }

    private func startLoop() {
        guard syncTask == nil else { return }
        syncTask = Task {
            var delay = 20
            while !Task.isCancelled && connected && automatic {
                if !busy {
                    busy = true
                    do {
                        try await sync()
                        status = outcome
                        delay = 20
                    } catch {
                        if !Task.isCancelled { status = error.localizedDescription }
                        delay = min(delay * 2, 300)
                    }
                    busy = false
                }
                try? await Task.sleep(for: .seconds(delay))
            }
        }
    }

    private func request(_ path: String, _ method: String = "GET", _ data: Data? = nil,
                         retry: Bool = true, refresh: String? = nil, query: [URLQueryItem] = []) async throws -> Data {
        guard let parts = URLComponents(string: server), parts.scheme == "https", parts.host != nil,
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.path.isEmpty || parts.path == "/", let base = parts.url else { throw URLError(.badURL) }
        var target = base.appendingPathComponent("api/v1/" + path)
        if !query.isEmpty { target.append(queryItems: query) }
        var req = URLRequest(url: target, timeoutInterval: 10)
        req.httpMethod = method
        req.httpBody = data
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("1", forHTTPHeaderField: "X-Dart-Client")
        req.setValue("1", forHTTPHeaderField: "X-Native")
        if let refresh { req.setValue(refresh, forHTTPHeaderField: "X-Refresh") }
        if connected { req.setValue("Bearer " + access, forHTTPHeaderField: "Authorization") }
        let body: Data
        let response: URLResponse
        do {
            let client = UserDefaults.standard.bool(forKey: "hub.privateCA." + server) ? pinnedSession : session
            (body, response) = try await client.data(for: req)
            reachable = true
        } catch {
            if !Task.isCancelled { reachable = false; retryLater() }
            throw error
        }
        let code = (response as? HTTPURLResponse)?.statusCode
        if code == 401 && path == "sessions/refresh" {
            UserDefaults.standard.set(true, forKey: "hub.signedOut." + credential)
            try? HubSecret.save(nil, for: credential)
            connected = false
            access = ""
            displays = []
            pending = nil
            throw URLError(.userAuthenticationRequired)
        }
        if code == 401, connected, retry {
            try await renew()
            return try await request(path, method, data, retry: false, query: query)
        }
        if code == 409 && path == "sync" { throw SyncFailure.stale }
        guard code == 200 else { throw URLError(code == 409 ? .cannotWriteToFile : .badServerResponse) }
        return body
    }

    private func accept(_ bytes: Data) throws {
        guard let obj = try JSONSerialization.jsonObject(with: bytes) as? [String: String],
              let access = obj["access"], let refresh = obj["refresh"] else { throw URLError(.cannotParseResponse) }
        try HubSecret.save(refresh, for: credential)
        self.access = access
        if let id = obj["session"] { sessionID = id }
        if let uid = obj["account"] {
            accountID = uid
            UserDefaults.standard.set(uid, forKey: "hub.account." + credential)
        } else {
            accountID = UserDefaults.standard.string(forKey: "hub.account." + credential) ?? ""
        }
        connected = true
    }

    private func renew() async throws {
        if let refreshing { return try await refreshing.value }
        let task = Task {
            guard let token = HubSecret.read(credential) else { throw URLError(.userAuthenticationRequired) }
            let bytes = try await request("sessions/refresh", "POST", retry: false, refresh: token)
            try accept(bytes)
        }
        refreshing = task
        defer { refreshing = nil }
        try await task.value
    }

    func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        Task {
            defer { busy = false }
            do {
                try await action()
                status = outcome
            } catch { status = error.localizedDescription }
        }
    }

    func statistics(days: Int) async throws -> [HubReport] {
        guard connected else { throw URLError(.userAuthenticationRequired) }
        let data = try await request("statistics/modes", query: [URLQueryItem(name: "days", value: String(days))])
        return try JSONDecoder().decode([HubReport].self, from: data)
    }

    func test() async throws { _ = try await request("health") }

    func login(_ password: String, register: Bool, restoring: Bool = false) async throws {
        if password.isEmpty && !register {
            try await renew()
        } else {
            let data = try JSONEncoder().encode(["name":name, "password":password])
            try accept(await request(register ? "auth/register" : "auth/login", "POST", data))
        }
        UserDefaults.standard.removeObject(forKey: "hub.signedOut." + credential)
        UserDefaults.standard.set(server, forKey: "hub.server")
        UserDefaults.standard.set(name, forKey: "hub.name")
        if !sessionID.isEmpty { UserDefaults.standard.set(sessionID, forKey: "hub.session." + credential) }
        else { sessionID = UserDefaults.standard.string(forKey: "hub.session." + credential) ?? "" }
        let mirrorKey = "hub.mirror." + credential + "|" + sessionID
        mirror = UUID(uuidString: UserDefaults.standard.string(forKey: mirrorKey) ?? "") ?? UUID()
        UserDefaults.standard.set(mirror.uuidString, forKey: mirrorKey)
        do { try openReplica() }
        catch { connected = false; access = ""; throw error }
        if restoring {
            try? await reloadDisplays()
        } else {
            if UserDefaults.standard.string(forKey: Self.optIn) == consentKey { schedule(true) }
            else { schedule(false) }
            try await reloadDisplays()
        }
    }

    func logout() async throws {
        UserDefaults.standard.set(true, forKey: "hub.signedOut." + credential)
        schedule(false)
        replica = HubReplica()
        replicaFile = nil
        lastSync = nil
        sender?.cancel()
        pending = nil
        defer {
            try? HubSecret.save(nil, for: credential)
            access = ""
            sessionID = ""
            connected = false
            displays = []
        }
        if !sessionID.isEmpty { _ = try await request("devices/" + sessionID, "DELETE") }
    }

    func pair(_ input: String, game: GameStore?) async throws {
        guard connected, let code = HubLAN.code(input, server: server) else { throw URLError(.badURL) }
        let state: Data
        if let game { state = try encode(game) }
        else {
            state = try JSONSerialization.data(withJSONObject: ["game":501,"active":0,"sets":1,"legs":1,
                "doubleOut":true,"players":[["name":"—","score":501,"legs":0,"sets":0,"average":0,
                "f9":0,"co":0,"highest":0,"tons":0,"big":0,"maxima":0]],"darts":[],"total":0,"status":"waiting"] as [String:Any])
        }
        if displays.isEmpty || game != nil { try await publish(state) }
        let result = try await request("displays/pair/" + mirror.uuidString, "POST", JSONEncoder().encode(["code":code]))
        let dict = try JSONDecoder().decode([String:String].self, from: result)
        guard let id = dict["id"] else { throw URLError(.cannotParseResponse) }
        displays.append(id)
        try await configure()
    }

    private struct ScreenOptions: Encodable {
        let mode, language: String
        let safe: Int
        let scale: Double
        let board, route, clock, heatmap, sound, animation: Bool
    }

    func reloadDisplays() async throws {
        struct RemoteScreen: Decodable { let id: String; let match: UUID }
        let result = try await request("displays")
        let linked = try JSONDecoder().decode([RemoteScreen].self, from: result).filter { $0.match == mirror }
        if !linked.isEmpty {
            struct Snapshot: Decodable { let revision: Int }
            let bytes = try await request("matches/" + mirror.uuidString + "/live")
            sequence = max(sequence, try JSONDecoder().decode(Snapshot.self, from: bytes).revision)
        } else {
            mirror = UUID()
            UserDefaults.standard.set(mirror.uuidString, forKey: "hub.mirror." + credential + "|" + sessionID)
        }
        displays = linked.map { $0.id }
    }

    func configure() async throws {
        let options = ScreenOptions(mode: mode, language: language, safe: safeMargin,
                                    scale: Double(sizePercent) / 100, board: showBoard, route: showRoute,
                                    clock: tvClock, heatmap: tvHeat, sound: tvSound, animation: tvAnimation)
        let body = try JSONEncoder().encode(options)
        for id in displays {
            _ = try await request("displays/" + id + "/" + mirror.uuidString, "PUT",
                                  body)
        }
    }

    func disconnect(_ id: String) async throws {
        _ = try await request("displays/" + id, "DELETE")
        displays.removeAll { $0 == id }
    }

    private func encode(_ game: GameStore, state: String? = nil) throws -> Data {
        let players: [[String:Any]] = game.players.map { p in
            let counts = p.analytics?.hits ?? [:]
            let heat = Dictionary(uniqueKeysWithValues: counts.map { (String($0.key), $0.value) })
            return ["heat":heat, "name":p.name, "score":p.score, "legs":p.legs, "sets":p.setCount, "average":p.threeDartAverage,
             "f9":p.firstNineAverage,"co":p.checkoutPercentage,"highest":p.highestCheckout ?? 0,
             "tons":p.tonPlus ?? 0,"big":p.tonFortyPlus ?? 0,"maxima":p.maximums ?? 0]
        }
        let phase = game.isMatchOver ? "completed" : game.winnerIndex == nil ? "active" : game.activePlayer.legs >= game.legsToWin ? "set" : "leg"
        var body: [String: Any] = ["game":game.gameType.rawValue,"active":game.activePlayerIndex,
            "players":players,"doubleOut":game.doubleOut,"legs":game.legsToWin,"sets":game.setsToWin,
            "darts":game.darts.map { $0.segment == 0 ? "MISS" : $0.label },"total":game.turnTotal,"status":state ?? phase]
        if let winner = game.winnerIndex { body["winner"] = winner }
        return try JSONSerialization.data(withJSONObject: body)
    }

    private func publish(_ data: Data) async throws {
        sequence += 1
        _ = try await request("mirror/" + mirror.uuidString + "/" + String(sequence), "PUT", data)
    }

    // Only coalesce display frames. Persistent game records are saved separately.
    func display(_ game: GameStore, state: String? = nil) {
        guard connected, !displays.isEmpty else { return }
        send(try? encode(game, state: state))
    }

    func send(_ data: Data?) {
        guard connected, !displays.isEmpty, let data else { return }
        pending = data
        guard sender == nil else { return }
        sender = Task {
            defer { sender = nil }
            var delay = 1
            while let frame = pending, !Task.isCancelled, !displays.isEmpty {
                pending = nil
                do { try await publish(frame); delay = 1; status = outcome }
                catch {
                    if Task.isCancelled { break }
                    if pending == nil { pending = frame }
                    status = error.localizedDescription
                    try? await Task.sleep(for: .seconds(delay))
                    delay = min(delay * 2, 30)
                }
            }
        }
    }
}

struct HubButton: View {
    var game: GameStore?
    var iconOnly = false
    @ObservedObject private var hub = MiniHub.shared
    @State private var opened = false
    @State private var scanning = false
    var body: some View {
        HStack(spacing: 14) {
            Button { opened = true } label: {
                if iconOnly { Label("Poveži TV", systemImage: "tv").labelStyle(.iconOnly) }
                else {
                    HStack(spacing: 6) {
                        Circle().fill(hub.connected && hub.reachable ? Color.green : hub.searching ? Color.orange : Color.secondary)
                            .frame(width: 9, height: 9)
                        Text(hub.connectionLabel)
                        if !hub.displays.isEmpty { Label(String(hub.displays.count), systemImage: "tv") }
                    }.font(.subheadline.bold()).frame(minHeight: 44)
                }
            }
            if !iconOnly {
                Button { if hub.connected { scanning = true } else { opened = true } } label: {
                    Label("Poveži TV", systemImage: "qrcode.viewfinder").font(.headline).frame(minHeight: 44)
                }.disabled(hub.busy)
            }
        }
        .task(id: hub.connected) {
            guard !iconOnly, hub.connected else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(45)) } catch { return }
                await hub.checkWhileVisible()
            }
        }
        #if os(iOS)
        .appScreen(isPresented: $opened) { HubSettings(game: game) }
        #else
        .sheet(isPresented: $opened) { HubSettings(game: game) }
        #endif
        .sheet(isPresented: $scanning) {
            TVScanner { raw in
                scanning = false
                hub.scan(raw, game: game) { opened = true }
            }
        }
    }
}

struct HubSettings: View {
    @State private var panel = 0
    let game: GameStore?
    @ObservedObject private var hub = MiniHub.shared
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var code = ""
    @State private var scanner = false
    @State private var pendingTV: (code: String, server: String, date: Date)?
    @State private var advanced = false
    @State private var confirm = false
    @State private var askSharing = false
    @State private var importing = false
    @State private var exporting = false
    @State private var file: BackupDocument?
    @State private var pendingArchive: LocalBackup?
    @ViewBuilder private var credentials: some View {
        TextField("Korisničko ime", text: $hub.name).disabled(hub.connected)
        if !hub.connected {
            SecureField("Lozinka (12+)", text: $password)
            if hub.hasConsent {
                Button("Isključi pozadinsku sinhronizaciju") { hub.schedule(false) }
            }
            Button("Prijava") { signIn(false) }.disabled(hub.server.isEmpty || hub.name.isEmpty)
            Button("Registracija") { signIn(true) }.disabled(hub.server.isEmpty || hub.name.isEmpty)
        } else {
            Button("Odjava") { hub.perform { try await hub.logout() } }
        }
        Text(hub.status).font(.callout)
    }

    var body: some View {
        NavigationStack {
            MatchForm(first: "MiniHub", second: hub.connected ? "Poveži TV" : "Prijava", stackInPortrait: !hub.connected) {
                Section("MiniHub") {
                    Text(hub.connectionLabel).bold()
                    if !hub.connected {
                        Button("Pronađi MiniHub") { hub.discover() }.disabled(hub.searching)
                        Button("Skeniraj TV kod", systemImage: "qrcode.viewfinder") { scanner = true }
                        if pendingTV != nil {
                            Text("TV kod je očitan. Prijavi se za povezivanje.").font(.callout)
                        }
                        if !hub.searching && !hub.reachable {
                            #if os(iOS)
                            Button("Otvori podešavanja aplikacije") {
                                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                            }
                            #endif
                        }
                    }
                    if !hub.server.isEmpty { Text(verbatim: hub.server).font(.caption) }
                    DisclosureGroup("Napredna podešavanja", isExpanded: $advanced) {
                        TextField("https://…", text: $hub.server).disabled(hub.connected)
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .textInputAutocapitalization(.never).keyboardType(.URL)
                            #endif
                        Button("Proveri vezu") { hub.perform { try await hub.test() } }
                    }
                    if !isTablet || hub.connected { credentials }
                }
            } trailing: {
                if isTablet && !hub.connected {
                    Section("Prijava") { credentials }
                }
                if hub.connected {
                    if isTablet {
                        Picker("MiniHub", selection: $panel) {
                            Text("Poveži TV").tag(0)
                            Text("Sinhronizacija").tag(1)
                            Text("Uvoz i izvoz").tag(2)
                            Text("Prikaz").tag(3)
                            Text("Podešavanja").tag(4)
                        }.pickerStyle(.menu)
                    }
                    if !isTablet || panel == 0 {
                        Section("Poveži TV") {
                            if let tv = URL(string: hub.server)?.appendingPathComponent("darts", isDirectory: true) {
                                Text("Na TV-u otvori \(tv.absoluteString) i skeniraj QR kod.").font(.callout)
                                ShareLink(item: tv) { Label("Podeli TV adresu", systemImage: "square.and.arrow.up") }
                                #if os(macOS)
                                Link("Otvori TV semafor", destination: tv)
                                #endif
                            }
                            Button("Skeniraj TV kod", systemImage: "qrcode.viewfinder") { scanner = true }
                            DisclosureGroup("Ručni unos i fotografija") {
                                TextField("TV kod", text: $code)
                                ResultQRReader(source: $code)
                                Button("Poveži TV") { hub.perform { try await hub.pair(code, game: game); code = "" } }
                            }
                        }
                        NavigationLink("MiniHub statistika") { HubStatistics(hub: hub) }
                    }
                    if !isTablet || panel == 1 || panel == 2 {
                        Section("Sinhronizacija") {
                            if !isTablet || panel == 1 {
                                Text("Sinhronizuje samo MiniHub kopiju. Lokalni podaci i iCloud ostaju nepromenjeni.")
                                Text(hub.name + " · " + hub.server)
                                NavigationLink("Zapisi i konflikti (\(hub.conflictCount))") {
                                    ReplicaBrowser(hub: hub)
                                }
                                Button("Sinhronizuj") { hub.perform { try await hub.sync() } }
                            }
                            if !isTablet || panel == 2 {
                                Button("Izaberi DartScore rezervnu kopiju") { importing = true }
                                    .fileImporter(isPresented: $importing, allowedContentTypes: [.propertyList]) { result in
                                        do {
                                            let url = try result.get()
                                            let scoped = url.startAccessingSecurityScopedResource()
                                            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                                            let archive = try PropertyListDecoder().decode(LocalBackup.self, from: Data(contentsOf: url))
                                            try archive.validate()
                                            pendingArchive = archive
                                            confirm = true
                                        } catch { hub.status = error.localizedDescription }
                                    }
                                    .confirmationDialog("Poslati sve iz kopije, uključujući priloge i podešavanja, na nalog \(hub.name) · \(hub.server)?", isPresented: $confirm, titleVisibility: .visible, presenting: pendingArchive) { archive in
                                        Button("Kopiraj i sinhronizuj") {
                                            pendingArchive = nil
                                            hub.perform { try hub.copyLocal(archive); try await hub.sync() }
                                        }
                                        Button("Otkaži", role: .cancel) { pendingArchive = nil }
                                    }
                                    .disabled(hub.queueCount > 0)
                                if hub.queueCount > 0 {
                                    Text("Pre novog uvoza sinhronizuj izmene i reši konflikte.")
                                }
                                Button("Izvezi MiniHub kopiju") {
                                    do {
                                        file = BackupDocument(data: try hub.replica.backupData())
                                        exporting = true
                                    } catch { hub.status = error.localizedDescription }
                                }
                                .disabled(hub.queueCount > 0 || hub.replica.cursor == 0)
                                .fileExporter(isPresented: $exporting, document: file, contentType: .propertyList, defaultFilename: "MiniHub-Backup") { result in
                                    if case .failure(let error) = result { hub.status = error.localizedDescription }
                                    file = nil
                                }
                                Text("Izvoz sadrži poslednje sinhronizovane zapise. Datoteka nije šifrovana.")
                            }
                            if !isTablet || panel == 1 {
                                if !hub.automatic { Button("Uključi pozadinsku sinhronizaciju") { hub.schedule(true) } }
                                if hub.automatic { Button("Zaustavi") { hub.schedule(false) } }
                                if hub.automatic {
                                    Toggle("Šalji nove rezultate", isOn: Binding(get: { hub.shareResults }, set: { value in
                                        if value { askSharing = true } else { hub.setSharing(false) }
                                    }))
                                    .confirmationDialog("Slati buduće završene partije, imena igrača i statistiku na nalog \(hub.name) · \(hub.server)?", isPresented: $askSharing, titleVisibility: .visible) {
                                        Button("Uključi slanje") { hub.setSharing(true) }
                                        Button("Otkaži", role: .cancel) {}
                                    }
                                }
                                Text("Bez slanja novih rezultata prenose se samo MiniHub izmene. Prethodna istorija se ne šalje automatski.")
                                if !hub.schedulingError.isEmpty { Text(hub.schedulingError).foregroundStyle(.orange) }
                                Text("Na čekanju: \(hub.queueCount)")
                                if let last = hub.lastSync { Text(last.formatted()) }
                            }
                        }
                    }
                    if !isTablet || panel >= 3 {
                        Section("Poveži TV") {
                            if !isTablet || panel == 3 {
                                Text("Upareni TV prikazuje naredne partije do prekida veze.")
                                Button("Osveži listu ekrana") { hub.perform { try await hub.reloadDisplays() } }
                                ForEach(hub.displays, id: \.self) { id in
                                    Button("Prekini vezu · \(String(id.prefix(6)))") { hub.perform { try await hub.disconnect(id) } }
                                }
                                Picker("Prikaz", selection: $hub.mode) {
                                    Text("Checkout").tag("checkout")
                                    Text("Klasični").tag("classic")
                                    Text("Minimalni").tag("minimal")
                                    Text("Statistika").tag("statistics")
                                }
                                Picker("Jezik", selection: $hub.language) {
                                    Text("English").tag("en")
                                    Text("Srpski").tag("sr")
                                }
                                Stepper("Margina · \(Double(hub.safeMargin) / 100, format: .percent.precision(.fractionLength(0)))", value: $hub.safeMargin, in: 0...8)
                                Stepper("Veličina · \(Double(hub.sizePercent) / 100, format: .percent.precision(.fractionLength(0)))", value: $hub.sizePercent, in: 75...110, step: 5)
                            }
                            if !isTablet || panel == 4 {
                                Toggle("Grafički Checkout", isOn: $hub.showBoard).disabled(hub.mode != "checkout")
                                Toggle("Tekstualni Checkout", isOn: $hub.showRoute)
                                Toggle("Mapa pogodaka · X01", isOn: $hub.tvHeat)
                                Toggle("Sat na TV ekranu", isOn: $hub.tvClock)
                                Toggle("Animacije", isOn: $hub.tvAnimation)
                                Toggle("Zvučni signali", isOn: $hub.tvSound)
                                if hub.tvSound { Text("Na TV ekranu pritisni dugme za zvuk da pregledač dozvoli reprodukciju.") }
                            }
                            Button("Primeni") { hub.perform { try await hub.configure() } }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(hub.busy)
            .sheet(isPresented: $scanner) {
                TVScanner { raw in
                    scanner = false
                    if hub.connected {
                        hub.scan(raw, game: game) {}
                    } else {
                        pendingTV = nil
                        hub.prepareTV(raw) { digits in
                            pendingTV = (digits, hub.server, Date())
                        }
                    }
                }
            }
            .onChange(of: hub.searching, initial: true) { _, searching in
                if !searching && !hub.connected && hub.server.isEmpty { advanced = true }
            }
            .onChange(of: hub.server) { _, value in
                if pendingTV?.server != value { pendingTV = nil }
            }
            .navigationTitle("MiniHub")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Gotovo") { dismiss() } } }
        }
        #if os(macOS)
        .frame(minWidth: 530, minHeight: 520)
        #endif
    }
    private func signIn(_ register: Bool) {
        hub.perform {
            try await hub.login(password, register: register)
            password = ""
            if let pending = pendingTV {
                pendingTV = nil
                guard pending.server == hub.server, Date().timeIntervalSince(pending.date) < 180 else {
                    throw TVPairError.rescan
                }
                do { try await hub.pair(pending.code, game: game) }
                catch { throw TVPairError.rescan }
            }
        }
    }
}

private enum TVPairError: LocalizedError {
    case rescan
    var errorDescription: String? { String(localized: "Prijava je uspela. Proveri TV i skeniraj važeći kod.") }
}

nonisolated struct TVPerformance: Encodable, Equatable {
    let darts, hits, marks, eliminations, best, count: Int
    nonisolated init(_ p: ModePlayer) {
        darts = p.darts
        hits = p.hits
        marks = p.marks
        eliminations = p.eliminations
        best = p.rounds.max() ?? 0
        count = p.rounds.count
    }
}

struct HubFrame: Encodable, Equatable {
    let mode: String
    let names: [String]
    let scores: [Int]
    var active = 0
    var winner: Int? = nil
    var target = 0
    var darts = 0
    var total = 0
    var value = 0
    var marks: [[Int]] = []
    var rounds: [[[String]]] = []
    var performance: [TVPerformance]?
}

extension View {
    func hubFrame(_ frame: HubFrame) -> some View {
        onChange(of: frame, initial: true) { _, current in
            guard !MiniHub.shared.displays.isEmpty else { return }
            MiniHub.shared.send(try? JSONEncoder().encode(current))
        }
    }
}

private struct ReplicaBrowser: View {
    @ObservedObject var hub: MiniHub
    @State private var search = ""
    var body: some View {
        List {
            ForEach(hub.replica.records.values.sorted {
                if $0.conflict != $1.conflict { return $0.conflict }
                return $0.id < $1.id
            }.filter { search.isEmpty || ($0.id + $0.label($0.value)).localizedCaseInsensitiveContains(search) }) { row in
                NavigationLink {
                    ReplicaDetail(hub: hub, key: row.id)
                } label: {
                    VStack(alignment: .leading) {
                        Text(verbatim: row.label(row.value))
                        Text(verbatim: NSLocalizedString("hub." + row.kind, value: row.kind, comment: "") + " · " + String(row.uuid.uuidString.prefix(8))).font(.caption)
                        if row.conflict { Text("Konflikt").foregroundStyle(.orange) }
                        else if row.pending != nil { Text("Na čekanju") }
                    }
                }
            }
        }
        .searchable(text: $search)
        .navigationTitle("MiniHub")
    }
}

private struct ReplicaDetail: View {
    @ObservedObject var hub: MiniHub
    let key: String
    @State private var name = ""
    @State private var deleting: HubReplica.Record?
    private func preview(_ bytes: Data?) -> String {
        guard let bytes else { return String(localized: "Obrisano") }
        guard var object = (try? JSONSerialization.jsonObject(with: bytes)) as? [String: Any] else { return "—" }
        for field in ["bytes", "photoData", "logoData"] {
            if let value = object[field] as? String {
                object[field] = SHA256.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
            }
        }
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])) ?? bytes
        return String(decoding: data, as: UTF8.self)
    }
    var body: some View {
        Form {
            if let row = hub.replica.records[key] {
                Section("MiniHub · rev. \(row.revision)") {
                    Text(verbatim: preview(row.remote)).textSelection(.enabled)
                }
                if row.pending != nil {
                    Section("Predlog sa uređaja") {
                        Text(verbatim: preview(row.value)).textSelection(.enabled)
                        Button("Zadrži verziju sa servera") { hub.perform { try hub.resolve(row, .server) } }
                        if row.conflict && (!row.immutable || row.value == nil) {
                            Button("Pripremi lokalnu verziju za slanje") { hub.perform { try hub.resolve(row, .local) } }
                        }
                    }
                }
                if !row.conflict && row.value != nil {
                    if row.kind == "profiles" {
                        TextField("Novo ime", text: $name)
                        Button("Izmeni MiniHub profil") { hub.perform { try hub.resolve(row, .rename(name)) } }
                    }
                    Button("Obriši sa MiniHuba", role: .destructive) { deleting = row }
                }
                let previous = hub.replica.history.filter { $0.id == key }
                if !previous.isEmpty {
                    DisclosureGroup("Prethodne verzije") {
                        ForEach(previous.indices, id: \.self) { index in
                            Text(verbatim: preview(previous[index].remote)).textSelection(.enabled)
                            if previous[index].pending != nil {
                                Text(verbatim: preview(previous[index].value)).textSelection(.enabled)
                            }
                        }
                    }
                }
                Text(hub.status)
            }
        }
        .formStyle(.grouped)
        .disabled(hub.busy)
        .confirmationDialog("Obrisati samo MiniHub kopiju pri sledećoj sinhronizaciji?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { row in
            Button("Obriši", role: .destructive) { hub.perform { try hub.resolve(row, .remove) } }
        }
    }
}
