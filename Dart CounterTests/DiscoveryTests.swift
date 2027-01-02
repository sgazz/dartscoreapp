import Foundation
import Testing
@testable import Dart_Counter

struct DiscoveryTests {
    @Test func acceptsOnlyLocalCandidates() {
        #expect(HubLAN.origin("192.168.2.2") == "https://192.168.2.2:8443")
        #expect(HubLAN.origin("172.31.10.8") != nil)
        for address in ["172.32.0.1", "127.0.0.1", "example.org", "10.0.0.1@domain", "10.0.0.1/path", "8.8.8.8"] {
            #expect(HubLAN.origin(address) == nil)
        }
    }

    @Test func pairingBoundToOrigin() {
        let server = "https://192.168.2.2:8443"
        #expect(HubLAN.code(server + "/darts/?controller#012345", server: server) == "012345")
        #expect(HubLAN.code(" 012345 ", server: server) == "012345")
        for input in ["12345", "١٢٣٤٥٦", "12345a", "https://example.org/darts/?controller#123456",
                      server + "/other#123456", "http://192.168.2.2:8443/darts/?controller#123456",
                      "https://192.168.2.2/darts/?controller#123456", "https://x@192.168.2.2:8443/darts/?controller#123456"] {
            #expect(HubLAN.code(input, server: server) == nil)
        }
    }

    @Test func scanBeforeLogin() {
        let path = "/darts/?controller#001234"
        #expect(HubLAN.pairingOrigin(HubLAN.home + path) == HubLAN.home)
        for url in ["https://example.com", "http://192.168.2.2:8443", "https://127.0.0.1:8443", "https://192.168.2.2:444"] {
            #expect(HubLAN.pairingOrigin(url + path) == nil)
        }
        #expect(HubLAN.pairingOrigin("001234") == nil)
    }

    @Test func discoveryResources() {
        let services = Bundle.main.infoDictionary?["NSBonjourServices"] as? [String]
        #expect(services?.contains(HubLAN.service) == true)
        #expect(!HubLAN.anchors.isEmpty)
    }
}
