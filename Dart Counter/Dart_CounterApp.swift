import SwiftUI

@main
struct Dart_CounterApp: App {
    @Environment(\.scenePhase) private var phase

    init() {
        ICloudSync.shared.start()
        _ = ModeResults.shared
        #if os(iOS)
        PhoneWatchConnectivity.shared.start()
        #endif
    }

    var body: some Scene {
        WindowGroup {
            #if os(macOS)
            MacDisplayRoot()
                .frame(minWidth: 900, minHeight: 640)
                .background(FullScreenOnLaunch())
            #else
            ContentView()
            #endif
        }
        .onChange(of: phase, initial: true) { _, value in
            if value == .active { Task { await MiniHub.shared.resumeSync(background: false) } }
            if value == .background { MiniHub.shared.enterBackground() }
        }
        #if os(iOS)
        .backgroundTask(.appRefresh("Gazza.Dart-Counter.minihub.refresh")) {
            await MiniHub.shared.resumeSync(background: true)
        }
        #endif
        #if os(macOS)
        .defaultSize(width: 1240, height: 820)
        .windowResizability(.contentMinSize)
        .commands { MacDisplayCommands() }
        #endif
    }
}

#if os(macOS)
private struct FullScreenOnLaunch: NSViewRepresentable {
    final class WindowProbe: NSView {
        private var requested = false
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, !requested else { return }
            requested = true
            DispatchQueue.main.async { [weak window] in
                guard let window, !window.styleMask.contains(.fullScreen),
                      ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
                window.toggleFullScreen(nil)
            }
        }
    }

    func makeNSView(context: Context) -> WindowProbe { WindowProbe() }
    func updateNSView(_ nsView: WindowProbe, context: Context) {}
}
#endif
