import SwiftUI
import Combine
import PhotosUI
import UniformTypeIdentifiers
import ImageIO

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

extension UTType {
    static let dartPlayerProfile = UTType(filenameExtension: "dartprofile", conformingTo: .json)!
}

struct PlayerProfile: nonisolated Codable, Identifiable, Hashable {
    let id: UUID
    var name: String
    var colorIndex: Int
    let createdAt: Date
    var avatarSymbol: String? = "person.fill"
    var photoData: Data?
    var logoData: Data?
}

struct PlayerProfileFile: nonisolated Codable {
    let formatVersion: Int
    let exportedAt: Date
    let profile: PlayerProfile
    var matches: [MatchRecord]? = nil

    nonisolated init(profile: PlayerProfile, matches: [MatchRecord] = []) {
        formatVersion = 2
        exportedAt = Date()
        self.profile = profile
        self.matches = matches
    }
}

struct PlayerProfileDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.dartPlayerProfile] }
    var profile: PlayerProfile
    var matches: [MatchRecord] = []

    init(profile: PlayerProfile, matches: [MatchRecord] = []) { self.profile = profile; self.matches = matches }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        profile = try decoder.decode(PlayerProfileFile.self, from: data).profile
        matches = try decoder.decode(PlayerProfileFile.self, from: data).matches ?? []
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return FileWrapper(regularFileWithContents: try encoder.encode(PlayerProfileFile(profile: profile, matches: matches)))
    }
}

struct PlayerProfileExport: Transferable, @unchecked Sendable {
    let profile: PlayerProfile
    var matches: [MatchRecord] = []

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .dartPlayerProfile) { item in
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(PlayerProfileFile(profile: item.profile, matches: item.matches))
            let safeName = item.profile.name.replacingOccurrences(of: "/", with: "-")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safeName).dartprofile")
            try data.write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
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

    func canUseName(_ name: String, excluding profileID: UUID? = nil) -> Bool {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return false }
        return !profiles.contains {
            $0.id != profileID && $0.name.caseInsensitiveCompare(cleaned) == .orderedSame
        }
    }

    @discardableResult
    func add(name: String, colorIndex: Int, avatarSymbol: String, photoData: Data?, logoData: Data? = nil) -> Bool {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canUseName(cleaned) else { return false }
        profiles.append(PlayerProfile(id: UUID(), name: cleaned, colorIndex: colorIndex, createdAt: Date(), avatarSymbol: avatarSymbol, photoData: photoData, logoData: logoData))
        sortAndSave()
        return true
    }

    @discardableResult
    func update(_ profile: PlayerProfile, name: String, colorIndex: Int, avatarSymbol: String, photoData: Data?, logoData: Data? = nil) -> Bool {
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard canUseName(cleaned, excluding: profile.id), let index = profiles.firstIndex(where: { $0.id == profile.id }) else { return false }
        profiles[index].name = cleaned
        profiles[index].colorIndex = colorIndex
        profiles[index].avatarSymbol = avatarSymbol
        profiles[index].photoData = photoData
        profiles[index].logoData = logoData
        sortAndSave()
        return true
    }

    @discardableResult
    func importProfile(_ profile: PlayerProfile) -> Bool {
        if profiles.contains(where: { $0.id == profile.id }) { return true }
        guard canUseName(profile.name) else { return false }
        profiles.append(profile)
        sortAndSave()
        return true
    }

    func setPhoto(_ data: Data?, for id: UUID) {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[index].photoData = data
        save()
    }

    func delete(id: UUID) {
        profiles.removeAll { $0.id == id }
        save()
    }

    private func sortAndSave() {
        profiles.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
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

enum ProfileAvatars {
    static let symbols = ["person.fill", "scope", "figure.archery", "trophy.fill", "star.fill", "flame.fill", "bolt.fill", "crown.fill"]
}

private extension Int {
    func modulo(_ divisor: Int) -> Int { ((self % divisor) + divisor) % divisor }
}

struct ProfileAvatarView: View {
    let profile: PlayerProfile
    var size: CGFloat = 48

    var body: some View {
        Group {
            if let data = profile.photoData, let image = platformImage(data: data) {
                image.resizable().scaledToFill()
            } else {
                ZStack {
                    ProfilePalette.color(profile.colorIndex)
                    Image(systemName: profile.avatarSymbol ?? "person.fill")
                        .resizable().scaledToFit().padding(size * 0.24).foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(.white.opacity(0.35), lineWidth: 1))
        .accessibilityHidden(true)
    }

    private func platformImage(data: Data) -> Image? {
        #if canImport(UIKit)
        guard let value = UIImage(data: data) else { return nil }
        return Image(uiImage: value)
        #elseif canImport(AppKit)
        guard let value = NSImage(data: data) else { return nil }
        return Image(nsImage: value)
        #else
        return nil
        #endif
    }
}

enum ProfileImageProcessor {
    static func thumbnail(from data: Data, logo: Bool = false) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: logo ? 128 : 256
              ] as CFDictionary),
              let output = CFDataCreateMutable(nil, 0),
              let destination = CGImageDestinationCreateWithData(output, (logo ? UTType.png : UTType.jpeg).identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.68] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}

struct PlayerProfilesView: View {
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.dynamicTypeSize) private var type
    @ObservedObject private var store = PlayerProfileStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var editorProfile: PlayerProfile?
    @State private var showNewProfile = false
    @State private var exportProfile: PlayerProfile?
    @State private var statisticsProfile: PlayerProfile?
    @State private var importing = false
    @State private var importError: String?
    @State private var profileToDelete: PlayerProfile?
    var showsCloseButton = true

    var body: some View {
        ScreenStack {
            MatchPages(count: store.profiles.count, rowHeight: widthClass == .compact ? 278 : 178) { range in
                List {
                    if store.profiles.isEmpty {
                        ContentUnavailableView("Nema profila", systemImage: "person.crop.circle.badge.plus", description: Text("Napravi profil sa avatarom ili fotografijom."))
                    } else {
                        Section {
                            ForEach(store.profiles[range]) { profile in
                                HStack(spacing: 12) {
                                    ProfileAvatarView(profile: profile, size: desktopSize(50, mac: 72))
                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack { Text(profile.name).font(.scoreHeading); PlayerLogo(data: profile.logoData, size: 36) }
                                        let summary = MatchHistoryStore.shared.statisticsSummary(for: profile)
                                        Text("\(summary.matches) mečeva")
                                            .font(.scoreNote).foregroundStyle(.secondary)
                                        let actions = isTablet && (widthClass == .compact || type.isAccessibilitySize)
                                            ? AnyLayout(VStackLayout(alignment: .leading))
                                            : AnyLayout(HStackLayout(spacing: isTablet ? 20 : nil))
                                        actions {
                                            Button("Uredi") { editorProfile = profile }.frame(minHeight: isTablet ? 44 : nil)
                                            Button("Statistika") { statisticsProfile = profile }.frame(minHeight: isTablet ? 44 : nil)
                                            Button("Podeli profil") { exportProfile = profile }.frame(minHeight: isTablet ? 44 : nil)
                                        }
                                        #if os(macOS)
                                        .buttonStyle(.bordered).controlSize(.large)
                                        #else
                                        .buttonStyle(.borderless)
                                        #endif
                                        .font(.scoreNote.bold())
                                        .tint(DartPalette.green)
                                    }
                                    Spacer()
                                    Button(role: .destructive) { profileToDelete = profile } label: {
                                        Label("Obriši profil", systemImage: "trash")
                                            .labelStyle(.iconOnly).frame(width: 44, height: 44)
                                            .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.borderless)
                                    .accessibilityValue(Text(profile.name))
                                }
                                .contentShape(Rectangle())
                                .padding(.vertical, 6)
                                .padding(.horizontal, 8)
                                .background(DartPalette.green.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                                .overlay(RoundedRectangle(cornerRadius: 14).stroke(DartPalette.green.opacity(0.22), lineWidth: 1))
                            }
                        } header: {
                            Label("IGRAČI", systemImage: "person.2.fill")
                                .foregroundStyle(DartPalette.green)
                        }
                    }
                }
            }
            .sportsScreen(library: true)
            .navigationTitle("Profili igrača")
            .toolbar {
                if showsCloseButton {
                    ToolbarItem(placement: .screenBack) { ScreenBack(fallback: "Gotovo") { dismiss() } }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Uvezi", systemImage: "square.and.arrow.down") { importing = true }
                    Button("Novi profil", systemImage: "plus") { showNewProfile = true }
                }
            }
        }
        .frame(idealWidth: 680, idealHeight: 650)
        .appScreen(isPresented: $showNewProfile) { ProfileEditorView().frame(idealWidth: 680, idealHeight: 650) }
        .appScreen(item: $editorProfile) { ProfileEditorView(profile: $0).frame(idealWidth: 680, idealHeight: 650) }
        .appScreen(item: $exportProfile) { ProfileExportPreview(profile: $0).frame(idealWidth: 680, idealHeight: 650) }
        .appScreen(item: $statisticsProfile) { PlayerStatisticsView(profile: $0) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.dartPlayerProfile]) { result in
            do {
                let url = try result.get()
                let accessing = url.startAccessingSecurityScopedResource()
                defer { if accessing { url.stopAccessingSecurityScopedResource() } }
                let data = try Data(contentsOf: url)
                let decoder = JSONDecoder()
                decoder.dateDecodingStrategy = .iso8601
                let file = try decoder.decode(PlayerProfileFile.self, from: data)
                guard (1...2).contains(file.formatVersion) else { throw CocoaError(.fileReadCorruptFile) }
                guard store.importProfile(file.profile) else {
                    throw CocoaError(.fileWriteFileExists, userInfo: [NSLocalizedDescriptionKey: String(localized: "Profil sa ovim imenom već postoji.")])
                }
                MatchHistoryStore.shared.importRecords(file.matches ?? [])
            } catch { importError = String(localized: "Profil nije moguće uvesti: \(error.localizedDescription)") }
        }
        .alert("Uvoz profila", isPresented: Binding(get: { importError != nil }, set: { if !$0 { importError = nil } })) {
            Button("U redu") { importError = nil }
        } message: { Text(importError ?? "") }
        .alert("Obrisati profil?", isPresented: Binding(
            get: { profileToDelete != nil },
            set: { if !$0 { profileToDelete = nil } }
        ), presenting: profileToDelete) { profile in
            Button("Obriši profil", role: .destructive) { store.delete(id: profile.id) }
            Button("Otkaži", role: .cancel) {}
        } message: { profile in
            Text("Profil: \(profile.name)\nIstorija ostaje sačuvana. Karijera i prilozi ostaju na uređaju. Za ponovni pristup karijeri pre brisanja sačuvaj profil putem opcije Podeli profil, pa ga kasnije uvezi.")
        }
    }
}

private struct ProfileEditorView: View {
    @Environment(\.dismiss) private var dismiss
    private let profile: PlayerProfile?
    @State private var name: String
    @State private var colorIndex: Int
    @State private var avatarSymbol: String
    @State private var photoData: Data?
    @State private var logoData: Data?
    @State private var logoItem: PhotosPickerItem?
    @State private var logoFile = false
    @State private var logoError = false
    @State private var photoItem: PhotosPickerItem?
    @State private var nameError: String?

    private var changed: Bool {
        name != (profile?.name ?? "") || colorIndex != (profile?.colorIndex ?? 0)
            || avatarSymbol != (profile?.avatarSymbol ?? "person.fill")
            || photoData != profile?.photoData || logoData != profile?.logoData
    }

    init(profile: PlayerProfile? = nil) {
        self.profile = profile
        _name = State(initialValue: profile?.name ?? "")
        _colorIndex = State(initialValue: profile?.colorIndex ?? 0)
        _avatarSymbol = State(initialValue: profile?.avatarSymbol ?? "person.fill")
        _logoData = State(initialValue: profile?.logoData)
        _photoData = State(initialValue: profile?.photoData)
    }

    var body: some View {
        ScreenStack {
            MatchForm(first: "OSNOVNO", second: "AVATAR ILI FOTOGRAFIJA") {
                Section("PREGLED") {
                    HStack { Spacer(); ProfileAvatarView(profile: previewProfile, size: 110); Spacer() }
                        .listRowBackground(Color.clear)
                }
                Section("OSNOVNO") {
                    TextField("Ime igrača", text: $name)
                    HStack {
                        ForEach(ProfilePalette.colors.indices, id: \.self) { index in
                            Button { colorIndex = index } label: {
                                Circle().fill(ProfilePalette.color(index)).frame(width: 26, height: 26)
                                    .overlay(Circle().stroke(.white, lineWidth: colorIndex == index ? 3 : 0))
                            }.buttonStyle(.plain)
                        }
                    }
                }
            } trailing: {
                Section("AVATAR ILI FOTOGRAFIJA") {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(ProfileAvatars.symbols, id: \.self) { symbol in
                                Button {
                                    avatarSymbol = symbol
                                    photoData = nil
                                } label: {
                                    Image(systemName: symbol).frame(width: 38, height: 38)
                                        .background(ProfilePalette.color(colorIndex).opacity(0.85), in: Circle())
                                        .overlay(Circle().stroke(.white, lineWidth: photoData == nil && avatarSymbol == symbol ? 3 : 0))
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label(photoData == nil ? "Izaberi fotografiju" : "Promeni fotografiju", systemImage: "photo")
                    }
                    if photoData != nil {
                        Button("Ukloni fotografiju", systemImage: "xmark.circle", role: .destructive) { photoData = nil }
                    }
                }
                Section("Dart logo") {
                    PlayerLogo(data: logoData, size: 96)
                    PhotosPicker(selection: $logoItem, matching: .images) {
                        Label("Logo iz fotografija", systemImage: "photo")
                    }
                    Button("Logo iz datoteke", systemImage: "folder") { logoFile = true }
                    if logoData != nil {
                        Button("Ukloni logo", role: .destructive) { logoData = nil }
                    }
                }
            }
            .fileImporter(isPresented: $logoFile, allowedContentTypes: [.image]) { result in
                do {
                    let url = try result.get()
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    try chooseLogo(Data(contentsOf: url, options: .mappedIfSafe))
                } catch { logoError = true }
            }
            .task(id: logoItem) {
                guard let item = logoItem else { return }
                defer { if item == logoItem { logoItem = nil } }
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw CocoaError(.fileReadCorruptFile) }
                    try Task.checkCancellation()
                    try chooseLogo(data)
                } catch { if !Task.isCancelled { logoError = true } }
            }
            .alert("Logo nije moguće učitati.", isPresented: $logoError) {}
            .sportsScreen(library: true)
            .navigationTitle(profile == nil ? "Novi profil" : "Uredi profil")
            .toolbar {
                ToolbarItem(placement: .screenBack) { ScreenBack(fallback: "Otkaži", confirm: changed) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sačuvaj") {
                        let saved: Bool
                        if let profile {
                            saved = PlayerProfileStore.shared.update(profile, name: name, colorIndex: colorIndex, avatarSymbol: avatarSymbol, photoData: photoData, logoData: logoData)
                        } else {
                            saved = PlayerProfileStore.shared.add(name: name, colorIndex: colorIndex, avatarSymbol: avatarSymbol, photoData: photoData, logoData: logoData)
                        }
                        if saved { dismiss() } else { nameError = String(localized: "Profil sa ovim imenom već postoji.") }
                    }.disabled(logoItem != nil || name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .alert("Ime profila", isPresented: Binding(get: { nameError != nil }, set: { if !$0 { nameError = nil } })) {
                Button("U redu") { nameError = nil }
            } message: { Text(nameError ?? "") }
            .onChange(of: photoItem) { _, item in
                Task {
                    guard let data = try? await item?.loadTransferable(type: Data.self) else { return }
                    photoData = ProfileImageProcessor.thumbnail(from: data)
                }
            }
        }
    }

    private func chooseLogo(_ data: Data) throws {
        guard let png = ProfileImageProcessor.thumbnail(from: data, logo: true) else { throw CocoaError(.fileReadCorruptFile) }
        logoData = png
    }

    private var previewProfile: PlayerProfile {
        PlayerProfile(id: profile?.id ?? UUID(), name: name, colorIndex: colorIndex, createdAt: profile?.createdAt ?? Date(), avatarSymbol: avatarSymbol, photoData: photoData, logoData: logoData)
    }
}

private struct ProfileExportPreview: View {
    @Environment(\.dismiss) private var dismiss
    let profile: PlayerProfile
    @State private var saving = false

    var body: some View {
        ScreenStack {
            VStack(spacing: 22) {
                Text("PREGLED SADRŽAJA").font(.caption.bold()).foregroundStyle(.secondary)
                ProfileAvatarView(profile: profile, size: 128)
                PlayerLogo(data: profile.logoData, size: 72)
                Text(profile.name).font(.largeTitle.bold())
                VStack(alignment: .leading, spacing: 10) {
                    Label("Ime, avatar i izabrana boja", systemImage: "person.text.rectangle")
                    Label(profile.photoData == nil ? "Bez lične fotografije" : "Fotografija je uključena", systemImage: "photo")
                    Label("Fajl može da se uveze u Dart Counter", systemImage: "arrow.down.doc")
                    Label("Uključena je kompletna sačuvana istorija i statistika, sa podacima protivnika iz tih mečeva.", systemImage: "chart.xyaxis.line")
                }
                .padding().frame(maxWidth: 430, alignment: .leading)
                .sportsSurface(radius: 16)
                HStack {
                    ShareLink(item: PlayerProfileExport(profile: profile, matches: MatchHistoryStore.shared.records(for: profile)), preview: SharePreview("Profil: \(profile.name)")) {
                        Label("Podeli", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                    }.sportsButton(prominent: true)
                    Button { saving = true } label: {
                        Label("Sačuvaj fajl", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity)
                    }.sportsButton()
                }.controlSize(.large)
                Spacer()
            }
            .padding(24)
            .sportsScreen(library: true)
            .navigationTitle("Podeli profil")
            .toolbar { ToolbarItem(placement: usesFullScreens ? .screenBack : .automatic) { ScreenBack(fallback: "Gotovo") { dismiss() } } }
        }
        .fileExporter(isPresented: $saving, document: PlayerProfileDocument(profile: profile, matches: MatchHistoryStore.shared.records(for: profile)), contentType: .dartPlayerProfile, defaultFilename: "\(profile.name).dartprofile") { _ in }
    }
}

struct PlayerLogo: View {
    let data: Data?
    let size: CGFloat

    var body: some View {
        if let data, let source = CGImageSourceCreateWithData(data as CFData, nil),
           let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: 128
           ] as CFDictionary) {
            Image(image, scale: 1, label: Text("Dart logo"))
                .resizable().scaledToFit().frame(width: size, height: size)
        }
    }
}
