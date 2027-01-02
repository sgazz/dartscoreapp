import SwiftUI
import Combine
#if os(iOS) || os(visionOS)
import UIKit
import AudioToolbox
#elseif os(macOS)
import AppKit
#endif

enum AppTheme: String, Codable, CaseIterable, Identifiable {
    case system, light, dark
    var id: String { rawValue }
    var title: String { switch self {
        case .system: String(localized: "Sistem")
        case .light: String(localized: "Svetla")
        case .dark: String(localized: "Tamna")
    } }
    var colorScheme: ColorScheme? { switch self { case .system: nil; case .light: .light; case .dark: .dark } }
}

struct UsabilityPreferences: Codable {
    var soundEnabled = true
    var hapticsEnabled = true
    var keepScreenAwake = true
    var theme: AppTheme = .system
}

@MainActor
final class UsabilitySettingsStore: ObservableObject {
    static let shared = UsabilitySettingsStore()
    @Published var preferences: UsabilityPreferences { didSet { save() } }
    private let key = "dart-counter.usability.v1"
    private var observer: AnyCancellable?

    private init() {
        if let data = ICloudSync.shared.load(forKey: key), let saved = try? JSONDecoder().decode(UsabilityPreferences.self, from: data) {
            preferences = saved
        } else { preferences = UsabilityPreferences() }
        observer = NotificationCenter.default.publisher(for: .dartICloudDataDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] note in
                guard note.userInfo?["key"] as? String == self?.key,
                      let data = ICloudSync.shared.load(forKey: self?.key ?? ""),
                      let saved = try? JSONDecoder().decode(UsabilityPreferences.self, from: data) else { return }
                self?.preferences = saved
            }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(preferences) else { return }
        ICloudSync.shared.save(data, forKey: key)
        IdleTimerManager.shared.settingsChanged(enabled: preferences.keepScreenAwake)
    }
}

enum FeedbackKind { case tap, selection, warning, success }

@MainActor
final class FeedbackManager {
    static let shared = FeedbackManager()
    private init() {}

    func play(_ kind: FeedbackKind) {
        let settings = UsabilitySettingsStore.shared.preferences
        if settings.soundEnabled { playSound(kind) }
        if settings.hapticsEnabled { playHaptic(kind) }
    }

    private func playSound(_ kind: FeedbackKind) {
        #if os(iOS) || os(visionOS)
        let id: SystemSoundID = switch kind { case .tap: 1104; case .selection: 1104; case .warning: 1053; case .success: 1025 }
        AudioServicesPlaySystemSound(id)
        #elseif os(macOS)
        if kind == .warning { NSSound.beep() }
        else { NSSound(named: kind == .success ? "Glass" : "Pop")?.play() }
        #endif
    }

    private func playHaptic(_ kind: FeedbackKind) {
        #if os(iOS)
        switch kind {
        case .tap: UIImpactFeedbackGenerator(style: .light).impactOccurred()
        case .selection: UISelectionFeedbackGenerator().selectionChanged()
        case .warning: UINotificationFeedbackGenerator().notificationOccurred(.warning)
        case .success: UINotificationFeedbackGenerator().notificationOccurred(.success)
        }
        #elseif os(macOS)
        NSHapticFeedbackManager.defaultPerformer.perform(kind == .success ? .alignment : .generic, performanceTime: .now)
        #elseif os(visionOS)
        // visionOS has no UIFeedbackGenerator haptic hardware.
        #endif
    }
}

@MainActor
final class IdleTimerManager {
    static let shared = IdleTimerManager()
    private var gameActive = false
    private var enabled = true
    #if os(macOS)
    private var activity: (any NSObjectProtocol)?
    #endif
    private init() {}

    func setGameActive(_ active: Bool) { gameActive = active; apply() }
    func settingsChanged(enabled: Bool) { self.enabled = enabled; apply() }

    private func apply() {
        let shouldPrevent = gameActive && enabled
        #if os(iOS) || os(visionOS)
        UIApplication.shared.isIdleTimerDisabled = shouldPrevent
        #elseif os(macOS)
        if shouldPrevent && activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleDisplaySleepDisabled], reason: "Dart partija je u toku")
        } else if !shouldPrevent, let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
        #endif
    }
}

struct UsabilitySettingsView: View {
    @ObservedObject private var store = UsabilitySettingsStore.shared
    @Environment(\.dismiss) private var dismiss
    var showsCloseButton = true

    var body: some View {
        ScreenStack {
            MatchForm(first: "Podešavanja", second: "Prenos podataka") {
                Section("POVRATNA INFORMACIJA") {
                    Toggle("Zvukovi", systemImage: "speaker.wave.2.fill", isOn: binding(\.soundEnabled))
                    Toggle("Haptika", systemImage: "waveform", isOn: binding(\.hapticsEnabled))
                }
                Section("TOKOM PARTIJE") {
                    Toggle("Ekran ostaje uključen", systemImage: "sun.max.fill", isOn: binding(\.keepScreenAwake))
                    Text("Važi samo dok je otvoren ekran aktivne partije.").font(.scoreNote).foregroundStyle(.secondary)
                }
                Section("IZGLED") {
                    #if os(macOS)
                    MacSizePicker()
                    #endif
                    #if os(macOS)
                    Text("Tema").font(.scoreBody.bold())
                    macSegments(AppTheme.allCases, selection: binding(\.theme)) { $0.title }
                    #else
                    Picker("Tema", selection: binding(\.theme)) {
                        ForEach(AppTheme.allCases) { Text($0.title).tag($0) }
                    }.matchPicker()
                    #endif
                }
            } trailing: {
                Section("MiniHub") { HubButton() }
                BackupSection()
                Section("PRISTUPAČNOST") {
                    Label("Podržani su VoiceOver i Dynamic Type", systemImage: "accessibility")
                    Text("Kontrole imaju minimalnu visinu od 44 pt i opisne oznake za čitač ekrana.").font(.scoreNote).foregroundStyle(.secondary)
                }
            }
            .sportsScreen(library: true)
            .navigationTitle("Podešavanja")
            .toolbar {
                if showsCloseButton {
                    ToolbarItem(placement: usesFullScreens ? .screenBack : .automatic) { ScreenBack { dismiss() } }
                }
            }
        }
        .preferredColorScheme(store.preferences.theme.colorScheme)
    }

    private func binding<T: Equatable>(_ keyPath: WritableKeyPath<UsabilityPreferences, T>) -> Binding<T> {
        Binding(
            get: { store.preferences[keyPath: keyPath] },
            set: { newValue in
                // Some controls update while SwiftUI is still reconciling the Form.
                // Publish on the next main-loop turn to avoid mutating observable state mid-update.
                DispatchQueue.main.async {
                    guard store.preferences[keyPath: keyPath] != newValue else { return }
                    store.preferences[keyPath: keyPath] = newValue
                }
            }
        )
    }
}
