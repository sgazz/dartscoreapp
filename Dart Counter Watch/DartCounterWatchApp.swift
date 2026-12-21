import SwiftUI

@main
struct DartCounterWatchApp: App {
    @StateObject private var store = WatchGameStore()
    var body: some Scene {
        WindowGroup { WatchRootView(store: store) }
    }
}
