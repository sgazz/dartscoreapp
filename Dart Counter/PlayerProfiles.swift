import SwiftUI
import Combine

struct PlayerProfile: Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var colorIndex: Int
    let createdAt: Date
}

@MainActor
final class PlayerProfileStore: ObservableObject {
    static let shared = PlayerProfileStore()
    @Published private(set) var profiles: [PlayerProfile] = []
    private let key = "dart-counter.player-profiles.v1"
    private var cloudObserver: AnyCancellable?

    private init() {
        reloadFromSync()
        cloudObserver = NotificationCenter.default.publisher(for: .dartICloudDataDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                guard notification.userInfo?["key"] as? String == self?.key else { return }
                self?.reloadFromSync()
            }
    }

    private func reloadFromSync() {
        guard let data = ICloudSync.shared.load(forKey: key),
              let saved = try? JSONDecoder().decode([PlayerProfile].self, from: data) else { return }
        profiles = saved
    }

    func add(name: String, colorIndex: Int) {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return }
        profiles.append(PlayerProfile(id: UUID(), name: cleaned, colorIndex: colorIndex, createdAt: Date()))
        profiles.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        save()
    }

    func delete(id: UUID) {
        profiles.removeAll { $0.id == id }
        save()
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(profiles) else { return }
        ICloudSync.shared.save(data, forKey: key)
    }
}

enum ProfilePalette {
    static let colors: [Color] = [DartPalette.red, DartPalette.green, DartPalette.cream, DartPalette.gold, DartPalette.darkRed, DartPalette.darkGreen, DartPalette.offWhite, DartPalette.charcoal]
    static func color(_ index: Int) -> Color { colors[index.modulo(colors.count)] }
}

private extension Int {
    func modulo(_ divisor: Int) -> Int { ((self % divisor) + divisor) % divisor }
}

struct PlayerProfilesView: View {
    @ObservedObject private var store = PlayerProfileStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var colorIndex = 0

    var body: some View {
        NavigationStack {
            List {
                Section("NOVI PROFIL") {
                    TextField("Ime igrača", text: $name)
                    HStack {
                        ForEach(ProfilePalette.colors.indices, id: \.self) { index in
                            Button {
                                colorIndex = index
                            } label: {
                                Circle()
                                    .fill(ProfilePalette.color(index))
                                    .frame(width: 25, height: 25)
                                    .overlay(Circle().stroke(.white, lineWidth: colorIndex == index ? 3 : 0))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Button("Dodaj profil", systemImage: "person.badge.plus") {
                        store.add(name: name, colorIndex: colorIndex)
                        name = ""
                        colorIndex = (colorIndex + 1) % ProfilePalette.colors.count
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                Section("IGRAČI") {
                    if store.profiles.isEmpty {
                        Text("Još nema sačuvanih profila.").foregroundStyle(.secondary)
                    }
                    ForEach(store.profiles) { profile in
                        HStack {
                            Circle().fill(ProfilePalette.color(profile.colorIndex)).frame(width: 14, height: 14)
                            Text(profile.name)
                            Spacer()
                        }
                        .swipeActions {
                            Button("Obriši", systemImage: "trash", role: .destructive) {
                                store.delete(id: profile.id)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Profili igrača")
            .toolbar { Button("Gotovo") { dismiss() } }
        }
        .frame(idealWidth: 620, idealHeight: 600)
    }
}
