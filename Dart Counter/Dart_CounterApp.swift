import SwiftUI

@main
struct Dart_CounterApp: App {
    init() {
        ICloudSync.shared.start()
        #if os(iOS)
        PhoneWatchConnectivity.shared.start()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        #if os(macOS)
        .defaultSize(width: 1240, height: 820)
        .windowResizability(.contentMinSize)
        #endif
    }
}
