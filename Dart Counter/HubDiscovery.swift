import Foundation
import Network
import Security

nonisolated enum HubLAN {
    static let service = "_dartscore._tcp"
    static let port = 8443
    // Only signed application updates may add a replacement CA.
    static let anchors = ["MiniHubLAN", "MiniHubNext"].compactMap { name -> SecCertificate? in
        guard let url = Bundle.main.url(forResource: name, withExtension: "cer"),
              let data = try? Data(contentsOf: url) else { return nil }
        return SecCertificateCreateWithData(nil, data as CFData)
    }

    static func origin(_ address: String) -> String? {
        guard let ip = IPv4Address(address), ip.debugDescription == address else { return nil }
        let octets = Array(ip.rawValue)
        guard octets[0] == 10 || (octets[0] == 192 && octets[1] == 168) ||
                (octets[0] == 172 && (16...31).contains(octets[1])) else { return nil }
        return "https://\(address):\(port)"
    }

    static func code(_ input: String, server: String) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits: String
        if text.count == 6 {
            digits = text
        } else {
            guard let url = URLComponents(string: text), let base = URLComponents(string: server),
                  url.scheme == "https", base.scheme == "https",
                  url.user == nil, url.password == nil, url.host != nil,
                  url.host?.lowercased() == base.host?.lowercased(), (url.port ?? 443) == (base.port ?? 443),
                  url.percentEncodedPath == "/darts/", url.query == "controller",
                  let fragment = url.fragment else { return nil }
            digits = fragment
        }
        guard digits.utf8.count == 6, digits.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return digits
    }
}

nonisolated final class HubRedirectPolicy: NSObject, URLSessionTaskDelegate {
    let localOnly: Bool
    init(localOnly: Bool = false) { self.localOnly = localOnly }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) {
        completionHandler(nil)
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              space.port == HubLAN.port, HubLAN.origin(space.host) != nil else {
            completionHandler(localOnly ? .cancelAuthenticationChallenge : .performDefaultHandling, nil)
            return
        }
        guard let trust = space.serverTrust, !HubLAN.anchors.isEmpty,
              SecTrustSetPolicies(trust, SecPolicyCreateSSL(true, space.host as CFString)) == errSecSuccess,
              SecTrustSetAnchorCertificates(trust, HubLAN.anchors as CFArray) == errSecSuccess,
              SecTrustSetAnchorCertificatesOnly(trust, localOnly) == errSecSuccess,
              SecTrustEvaluateWithError(trust, nil) else {
            completionHandler(.cancelAuthenticationChallenge, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }
}

@MainActor
final class HubDiscovery {
    private var browser: NWBrowser?
    private var timeout: Task<Void, Never>?
    private var probes = [String: Task<Void, Never>]()
    private var generation = UUID()
    private let session = URLSession(configuration: .ephemeral, delegate: HubRedirectPolicy(localOnly: true), delegateQueue: nil)

    func stop() {
        generation = UUID()
        browser?.cancel()
        browser = nil
        timeout?.cancel()
        probes.values.forEach { $0.cancel() }
        probes = [:]
    }

    func search(_ done: @escaping @MainActor (String?) -> Void) {
        stop()
        let token = generation
        let scan = NWBrowser(for: .bonjourWithTXTRecord(type: HubLAN.service, domain: "local."), using: .tcp)
        browser = scan
        scan.browseResultsChangedHandler = { [weak self] results, _ in
            let addresses = results.compactMap { result -> String? in
                guard case .bonjour(let txt) = result.metadata else { return nil }
                return txt.dictionary["ip"].flatMap(HubLAN.origin)
            }
            Task { @MainActor [weak self] in
                guard let self, self.generation == token else { return }
                for address in addresses where self.probes.count < 6 && self.probes[address] == nil {
                    self.probes[address] = Task {
                        guard let url = URL(string: address + "/api/v1/health"),
                              let (data, response) = try? await self.session.data(for: URLRequest(url: url, timeoutInterval: 4)),
                              (response as? HTTPURLResponse)?.statusCode == 200,
                              let json = try? JSONDecoder().decode([String:String].self, from: data),
                              json["version"]?.hasPrefix("dc") == true, self.generation == token else { return }
                        self.stop()
                        done(address)
                    }
                }
            }
        }
        scan.start(queue: .main)
        timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(9))
            guard let self, self.generation == token else { return }
            self.stop()
            done(nil)
        }
    }
}
