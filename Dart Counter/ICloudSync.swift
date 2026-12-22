import Foundation

extension Notification.Name {
    static let dartICloudDataDidChange = Notification.Name("dart-counter.iCloud-data-did-change")
}

private struct SyncEnvelope: Codable {
    let modifiedAt: Date
    let data: Data
}

final class ICloudSync: @unchecked Sendable {
    static let shared = ICloudSync()
    private let cloud = NSUbiquitousKeyValueStore.default
    private let localSuffix = ".sync-envelope"
    private var started = false
    private init() {}

    func start() {
        guard !started else { return }
        started = true
        NotificationCenter.default.addObserver(self, selector: #selector(cloudChanged(_:)), name: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: cloud)
        _ = cloud.synchronize()
    }

    func synchronize() { _ = cloud.synchronize() }

    func save(_ data: Data, forKey key: String) {
        let envelope = SyncEnvelope(modifiedAt: Date(), data: data)
        guard let encoded = try? JSONEncoder().encode(envelope) else { return }
        UserDefaults.standard.set(encoded, forKey: key + localSuffix)
        cloud.set(encoded, forKey: key)
    }

    func load(forKey key: String) -> Data? {
        let local = envelope(from: UserDefaults.standard.data(forKey: key + localSuffix))
        let remote = envelope(from: cloud.data(forKey: key))
        let newest: SyncEnvelope?
        switch (local, remote) {
        case let (local?, remote?): newest = local.modifiedAt >= remote.modifiedAt ? local : remote
        case let (local?, nil): newest = local
        case let (nil, remote?): newest = remote
        case (nil, nil):
            if let legacy = UserDefaults.standard.data(forKey: key) {
                save(legacy, forKey: key)
                return legacy
            }
            return nil
        }
        if let newest, let encoded = try? JSONEncoder().encode(newest) {
            UserDefaults.standard.set(encoded, forKey: key + localSuffix)
            return newest.data
        }
        return nil
    }

    func remove(forKey key: String) {
        UserDefaults.standard.removeObject(forKey: key + localSuffix)
        UserDefaults.standard.removeObject(forKey: key)
        cloud.removeObject(forKey: key)
    }

    private func envelope(from data: Data?) -> SyncEnvelope? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(SyncEnvelope.self, from: data)
    }

    @objc private func cloudChanged(_ notification: Notification) {
        guard let keys = notification.userInfo?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String] else { return }
        for key in keys {
            guard let remoteData = cloud.data(forKey: key), let remote = envelope(from: remoteData) else { continue }
            let local = envelope(from: UserDefaults.standard.data(forKey: key + localSuffix))
            guard local == nil || remote.modifiedAt > local!.modifiedAt else { continue }
            UserDefaults.standard.set(remoteData, forKey: key + localSuffix)
            DispatchQueue.main.async {
                NotificationCenter.default.post(
                    name: .dartICloudDataDidChange,
                    object: nil,
                    userInfo: ["key": key]
                )
            }
        }
    }
}
