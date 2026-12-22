import SwiftUI

@main
struct DartCounterWatchApp: App {
    @StateObject private var store = WatchGameStore()
    @Environment(\.scenePhase) private var scenePhase
    var body: some Scene {
        WindowGroup {
            WatchRootView(store: store)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { store.refresh() }
                }
        }
    }
}
