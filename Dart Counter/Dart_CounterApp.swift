import SwiftUI

@main
struct Dart_CounterApp: App {
    init() {
        ICloudSync.shared.start()
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
