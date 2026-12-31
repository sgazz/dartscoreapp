import SwiftUI
import Combine
import Security
import CryptoKit

private final class HubRedirectPolicy: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

// Separate credentials by server and account. Never copy secrets to iCloud.
private enum HubSecret {
    static func key(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "DartCounter.MiniHub",
         kSecAttrAccount as String: account]
    }

    static func save(_ token: String?, for account: String) throws {
        var item = key(account)
        SecItemDelete(item as CFDictionary)
        guard let token else { return }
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
    @Published var mode = "checkout"
    @Published var language = Locale.current.language.languageCode?.identifier == "sr" ? "sr" : "en"
    private var credential: String { server + "|" + name }
    private var sessionID = ""
    private var access = ""
    private var mirror = UUID()
    private var sequence = 0
    private var pending: Data?
    private var sender: Task<Void, Never>?
    private let session = URLSession(configuration: .ephemeral, delegate: HubRedirectPolicy(), delegateQueue: nil)
    private var refreshing: Task<Void, Error>?

    // Explicit opt-in, append-only bridge while iCloud is still authoritative.
    // The journal survives interrupted requests and never crosses server/account boundaries.
    private struct Entry: Codable {
        let op: UUID
        let kind: String
        let id: UUID
        let bytes: Data
    }
    private struct Journal: Codable {
        var cursor = 0
        var known = Set<String>()
        var pending: [Entry] = []
    }
    @Published var queued = 0
    @Published var lastSync: Date?
    @Published var automatic = false
    private var syncTask: Task<Void, Never>?
    private var accountID = ""

    func schedule(_ enabled: Bool) {
        syncTask?.cancel()
        automatic = enabled
        guard enabled else { return }
        syncTask = Task {
            var delay = 20
            while !Task.isCancelled && connected && automatic {
                if !busy {
                    busy = true
                    do {
                        try await sync()
                        status = String(localized: "Uspešno")
                        delay = 20
                    } catch {
                        status = error.localizedDescription
                        delay = min(delay * 2, 300)
                    }
                    busy = false
                }
                try? await Task.sleep(for: .seconds(delay))
            }
        }
    }

    func sync() async throws {
        guard connected, UUID(uuidString: accountID) != nil else { throw URLError(.userAuthenticationRequired) }
        let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let key = SHA256.hash(data: Data((server + "|" + accountID).utf8)).map { String(format: "%02x", $0) }.joined()
        let file = root.appendingPathComponent("hub-" + key + ".json")
        var journal = FileManager.default.fileExists(atPath: file.path)
            ? try JSONDecoder().decode(Journal.self, from: Data(contentsOf: file)) : Journal()
        let encoder = JSONEncoder()
        func save() throws {
            try encoder.encode(journal).write(to: file, options: .atomic)
            queued = journal.pending.count
        }
        func enqueue<T: Encodable>(_ kind: String, _ id: UUID, _ value: T) throws {
            if journal.known.insert(kind + id.uuidString).inserted {
                journal.pending.append(Entry(op: UUID(), kind: kind, id: id, bytes: try encoder.encode(value)))
            }
        }
        let people = PlayerProfileStore.shared
        let history = MatchHistoryStore.shared
        let modes = ModeResults.shared
        for p in people.profiles { try enqueue("profiles", p.id, p) }
        for m in history.matches { try enqueue("matches", m.id, m) }
        for m in modes.entries { try enqueue("modeResults", m.id, m) }
        try save()
        while !journal.pending.isEmpty {
            let batch = journal.pending.prefix(20)
            let changes: [[String: Any]] = try batch.map { entry in
                ["op": entry.op.uuidString, "kind": entry.kind, "id": entry.id.uuidString,
                 "base": 0, "payload": try JSONSerialization.jsonObject(with: entry.bytes)]
            }
            _ = try await request("sync", "POST", JSONSerialization.data(withJSONObject: changes))
            journal.pending.removeFirst(changes.count)
            try save()
        }
        while true {
            let bytes = try await request("sync", query: [URLQueryItem(name: "after", value: String(journal.cursor))])
            guard let rows = try JSONSerialization.jsonObject(with: bytes) as? [[String:Any]] else { throw URLError(.cannotParseResponse) }
            for row in rows {
                guard let seq = row["seq"] as? Int, let kind = row["kind"] as? String,
                      let raw = row["id"] as? String, let id = UUID(uuidString: raw) else { throw URLError(.cannotParseResponse) }
                if let payload = row["payload"] as? [String:Any], !journal.known.contains(kind + id.uuidString) {
                    let data = try JSONSerialization.data(withJSONObject: payload)
                    switch kind {
                    case "profiles":
                        let p = try JSONDecoder().decode(PlayerProfile.self, from: data)
                        guard p.id == id, people.importProfile(p) else { throw URLError(.cannotWriteToFile) }
                    case "matches":
                        let m = try JSONDecoder().decode(MatchRecord.self, from: data)
                        guard m.id == id, (1...4).contains(m.players.count) else { throw URLError(.cannotParseResponse) }
                        history.importRecords([m])
                    case "modeResults":
                        let m = try JSONDecoder().decode(ModeResult.self, from: data)
                        guard m.id == id, m.valid else { throw URLError(.cannotParseResponse) }
                        modes.merge([m])
                    default: break
                    }
                }
                journal.known.insert(kind + id.uuidString)
                journal.cursor = seq
            }
            try save()
            if rows.count < 100 { break }
        }
        lastSync = Date()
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
        let (body, response) = try await session.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode
        if code == 401, connected, retry {
            try await renew()
            return try await request(path, method, data, retry: false, query: query)
        }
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
                status = String(localized: "Uspešno")
            } catch { status = error.localizedDescription }
        }
    }

    func test() async throws { _ = try await request("health") }

    func login(_ password: String, register: Bool) async throws {
        if password.isEmpty && !register {
            try await renew()
        } else {
            let data = try JSONEncoder().encode(["name":name, "password":password])
            try accept(await request(register ? "auth/register" : "auth/login", "POST", data))
        }
        UserDefaults.standard.set(server, forKey: "hub.server")
        UserDefaults.standard.set(name, forKey: "hub.name")
        if !sessionID.isEmpty { UserDefaults.standard.set(sessionID, forKey: "hub.session." + credential) }
        else { sessionID = UserDefaults.standard.string(forKey: "hub.session." + credential) ?? "" }
        let mirrorKey = "hub.mirror." + credential + "|" + sessionID
        mirror = UUID(uuidString: UserDefaults.standard.string(forKey: mirrorKey) ?? "") ?? UUID()
        UserDefaults.standard.set(mirror.uuidString, forKey: mirrorKey)
        try await reloadDisplays()
    }

    func logout() async throws {
        schedule(false)
        queued = 0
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
        let code = URLComponents(string: input)?.fragment ?? input
        guard code.count == 6, code.allSatisfy(\.isNumber) else { throw URLError(.badURL) }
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
        let board, route: Bool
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
                                    scale: Double(sizePercent) / 100, board: showBoard, route: showRoute)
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
            ["name":p.name, "score":p.score, "legs":p.legs, "sets":p.setCount, "average":p.threeDartAverage,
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
                do { try await publish(frame); delay = 1; status = String(localized: "Uspešno") }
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
    @State private var opened = false
    var body: some View {
        Button { opened = true } label: {
            if iconOnly { Label("Poveži TV", systemImage: "tv").labelStyle(.iconOnly) }
            else { Label("Poveži TV", systemImage: "tv") }
        }
        .sheet(isPresented: $opened) { HubSettings(game: game) }
    }
}

struct HubSettings: View {
    let game: GameStore?
    @ObservedObject private var hub = MiniHub.shared
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var code = ""
    @State private var confirm = false
    var body: some View {
        NavigationStack {
            Form {
                Section("MiniHub") {
                    TextField("https://…", text: $hub.server).disabled(hub.connected)
                    Button("Proveri vezu") { hub.perform { try await hub.test() } }
                    TextField("Korisničko ime", text: $hub.name).disabled(hub.connected)
                    if !hub.connected {
                        SecureField("Lozinka (12+)", text: $password)
                        Button("Prijava") { signIn(false) }
                        Button("Registracija") { signIn(true) }
                    } else {
                        Button("Odjava") { hub.perform { try await hub.logout() } }
                    }
                    Text(hub.status).font(.callout)
                }
                if hub.connected {
                    Section("Sinhronizacija") {
                        Text("Dodaje nove profile, mečeve i treninge u oba smera. Ne prenosi izmene ni brisanja. iCloud ostaje aktivan.")
                        Text(hub.name + " · " + hub.server)
                        Button("Sinhronizuj") { confirm = true }
                            .confirmationDialog("Podeliti podatke sa ovim nalogom?", isPresented: $confirm, titleVisibility: .visible) {
                                Button("Sinhronizuj") { hub.perform { try await hub.sync() } }
                                Button("Automatski tokom sesije") { hub.schedule(true) }
                                Button("Otkaži", role: .cancel) {}
                            }
                        if hub.automatic { Button("Zaustavi") { hub.schedule(false) } }
                        Text("Na čekanju: \(hub.queued)")
                        if let last = hub.lastSync { Text(last.formatted()) }
                    }
                    Section("Poveži TV") {
                        Text("Upareni TV prikazuje naredne partije do prekida veze.")
                        TextField("TV kod", text: $code)
                        ResultQRReader(source: $code)
                        Button("Poveži TV") { hub.perform { try await hub.pair(code, game: game); code = "" } }
                        Button("Osveži listu ekrana") { hub.perform { try await hub.reloadDisplays() } }
                        ForEach(hub.displays, id: \.self) { id in
                            Button("Prekini vezu · \(String(id.prefix(6)))") { hub.perform { try await hub.disconnect(id) } }
                        }
                        Picker("Prikaz", selection: $hub.mode) {
                            ForEach(["checkout","classic","minimal","statistics"],id:\.self) { Text(verbatim:$0.capitalized) }
                        }
                        Picker("Jezik", selection: $hub.language) {
                            Text("English").tag("en")
                            Text("Srpski").tag("sr")
                        }
                        Stepper("Margina · \(hub.safeMargin)%", value: $hub.safeMargin, in: 0...8)
                        Stepper("Veličina · \(hub.sizePercent)%", value: $hub.sizePercent, in: 75...110, step: 5)
                        Toggle("Grafički Checkout", isOn: $hub.showBoard).disabled(hub.mode != "checkout")
                        Toggle("Tekstualni Checkout", isOn: $hub.showRoute)
                        Button("Primeni") { hub.perform { try await hub.configure() } }
                    }
                }
            }
            .formStyle(.grouped)
            .disabled(hub.busy)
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
        }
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
}

extension View {
    func hubFrame(_ frame: HubFrame) -> some View {
        onChange(of: frame, initial: true) { _, current in
            guard !MiniHub.shared.displays.isEmpty else { return }
            MiniHub.shared.send(try? JSONEncoder().encode(current))
        }
    }
}
