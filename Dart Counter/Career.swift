import SwiftUI
import Charts
import QuickLook
import PhotosUI
import ImageIO
import Combine
import UniformTypeIdentifiers

nonisolated struct CareerMatch: Identifiable, Codable, Equatable {
    var id = UUID()
    var opponent = ""
    var round = ""
    var score = ""
    enum Outcome: String, Codable { case win, loss, draw, walkover }
    var outcome: Outcome?
}

nonisolated struct CareerEntry: Identifiable, Codable, Equatable {
    enum Status: String, Codable { case planned, ongoing, finished }
    var id = UUID()
    let profileID: UUID
    var title = ""
    var date = Date()
    var location = ""
    var discipline = ""
    var category = ""
    var status = Status.finished
    var placement = ""
    var achievement = ""
    var awards: Set<CareerAward>?
    var season: String?

    var seasonName: String {
        let name = season?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? String(Calendar(identifier: .gregorian).component(.year, from: date)) : name
    }

    var distinctions: [CareerAward] {
        let chosen = CareerAward.allCases.filter { awards?.contains($0) == true }
        return chosen.isEmpty && !achievement.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [.other] : chosen
    }

    var attachments: [CareerAttachment]?
    var portable: Self {
        var copy = self
        copy.attachments = nil
        return copy
    }
    var source = ""
    var matches: [CareerMatch] = []

    var valid: Bool {
        !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        matches.allSatisfy { !$0.opponent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } &&
        Set(matches.map(\.id)).count == matches.count
    }
}

nonisolated struct CareerArchive: Codable {
    var version = 1
    let profileID: UUID
    let entries: [CareerEntry]

    func merging(into existing: [CareerEntry], for player: UUID) throws -> [CareerEntry] {
        guard version == 1, profileID == player,
              entries.allSatisfy({ $0.profileID == player && $0.valid }),
              Set(entries.map(\.id)).count == entries.count else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let ids = Set(existing.map(\.id))
        return existing + entries.filter { !ids.contains($0.id) }.map(\.portable)
    }
}

@MainActor
final class CareerStore: ObservableObject {
    static let shared = CareerStore(url: URL.applicationSupportDirectory
        .appending(path: "DartScoreUltima/career-v1.json"))
    @Published private(set) var entries: [CareerEntry] = []
    private(set) var failed = false
    private let url: URL

    init(url: URL) {
        self.url = url
        do {
            entries = try JSONDecoder().decode([CareerEntry].self, from: Data(contentsOf: url))
            failed = Set(entries.map(\.id)).count != entries.count || !entries.allSatisfy(\.valid)
        } catch CocoaError.fileReadNoSuchFile {
            // First launch.
        } catch { failed = true }
    }

    func save(_ updated: [CareerEntry]) throws {
        guard !failed, updated.allSatisfy(\.valid), Set(updated.map(\.id)).count == updated.count
        else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(updated).write(to: url, options: .atomic)
        entries = updated
    }
}

private struct CareerDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data
    init(_ archive: CareerArchive) throws { data = try JSONEncoder().encode(archive) }
    init(configuration: ReadConfiguration) throws {
        guard let bytes = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        data = bytes
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct CareerView: View {
    @State private var page = 0
    @Environment(\.horizontalSizeClass) private var widthClass
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var profiles = PlayerProfileStore.shared
    @ObservedObject private var store = CareerStore.shared
    @State private var selected: UUID?
    @State private var draft: CareerEntry?
    @State private var showProfiles = false
    @State private var document: CareerDocument?
    @State private var exporting = false
    @State private var importing = false
    @State private var pending: CareerArchive?
    @State private var confirmImport = false
    @State private var error = false
    @State private var noChanges = false

    var body: some View {
        ScreenStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if store.failed {
                        Text("Podaci karijere nisu dostupni. Upis je zaustavljen radi zaštite podataka.")
                    } else if let player = profiles.profiles.first(where: { $0.id == selected }) ?? profiles.profiles.first {
                        card(player)
                    } else {
                        Button("Profili") { showProfiles = true }
                        Text("Prvo napravi profil igrača.")
                    }
                }
                .padding().frame(maxWidth: desktopSize(620, mac: 940))
            }
            .background { CareerBackground() }
            .navigationTitle("Karijera")
            .toolbar { ToolbarItem(placement: .screenBack) { ScreenBack(fallback: "Zatvori") { dismiss() } } }
            .appScreen(isPresented: $showProfiles) { PlayerProfilesView() }
            .appScreen(item: $draft) { entry in
                CareerEditor(entry: entry, existing: store.entries.contains { $0.id == entry.id }) { value in
                    guard profiles.profiles.contains(where: { $0.id == entry.profileID }) else {
                        throw CocoaError(.fileWriteUnknown)
                    }
                    var updated = store.entries.filter { $0.id != entry.id }
                    if let value { updated.append(value) }
                    try store.save(updated)
                    for file in entry.attachments ?? [] where value?.attachments?.contains(file) != true {
                        try? FileManager.default.removeItem(at: file.url)
                    }
                }
            }
            .fileExporter(isPresented: $exporting, document: document, contentType: .json,
                          defaultFilename: "DartScore-Career") { result in
                if case .failure = result { error = true }
            }
            .alert("Proveri datoteku, profil i pristup podacima.", isPresented: $error) {}
            .alert("Nema novih nastupa.", isPresented: $noChanges) {}
        }.preferredColorScheme(.dark)
    }

    @ViewBuilder private func identityPanel(_ player: PlayerProfile, _ rows: [CareerEntry]) -> some View {
        CareerPlayerCard(player: player, players: profiles.profiles, rows: rows, selected: $selected)
            .id(player.id)
        ModeCareer(player: player)
    }

    @ViewBuilder private func careerActions(_ player: PlayerProfile) -> some View {
        Button {
            draft = CareerEntry(profileID: player.id)
        } label: {
            Label("Dodaj nastup", systemImage: "plus").frame(maxWidth: .infinity, minHeight: 44)
        }.sportsButton(prominent: true).tint(DartPalette.red)
        NavigationLink {
            TrophyRoom(player: player).detailBack()
        } label: {
            HStack {
                Label("Vitrina trofeja i medalja", systemImage: "trophy.fill").font(.scoreHeading)
                Spacer()
                Image(systemName: "chevron.right")
            }.padding().foregroundStyle(DartPalette.cream)
                .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(DartPalette.gold.opacity(0.65)))
        }.buttonStyle(.plain)
        NavigationLink {
            SeasonDashboard(player: player).detailBack()
        } label: {
            HStack {
                Label("Statistika po sezonama", systemImage: "chart.xyaxis.line").font(.scoreHeading)
                Spacer()
                Image(systemName: "chevron.right")
            }.padding().foregroundStyle(Color.white)
                .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(DartPalette.green.opacity(0.65)))
        }.buttonStyle(.plain)
        NavigationLink {
            CareerCVScreen(player: player).detailBack()
        } label: {
            HStack {
                Label("Sportski CV (PDF)", systemImage: "doc.richtext").font(.scoreHeading)
                Spacer()
                Image(systemName: "chevron.right")
            }.padding().foregroundStyle(.white)
                .background(.black.opacity(0.7), in: RoundedRectangle(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(DartPalette.red.opacity(0.65)))
        }.buttonStyle(.plain)
    }

    @ViewBuilder private func card(_ player: PlayerProfile) -> some View {
        let rows = store.entries.filter { $0.profileID == player.id }.sorted { $0.date > $1.date }
        if isTablet {
            Picker("Karijera", selection: $page) {
                Text("Karijera").tag(0)
                Text("Takmičenja").tag(1)
                Text("Uvoz i izvoz").tag(2)
            }.matchPicker().frame(minHeight: 48)
            if page != 0 { Text(player.name).font(.scoreHeading) }
        }
        if !isTablet || page == 0 {
            if isTablet && widthClass == .regular {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 20) {
                        VStack(spacing: 16) { identityPanel(player, rows) }.frame(minWidth: 390)
                        VStack(spacing: 16) { careerActions(player) }.frame(minWidth: 330)
                    }
                    VStack(spacing: 16) {
                        identityPanel(player, rows)
                        careerActions(player)
                    }
                }
            } else {
                identityPanel(player, rows)
                careerActions(player)
            }
        }
        if !isTablet || page == 1 {
            Text("Takmičenja").font(.scoreHeading)
            if rows.isEmpty { Text("Još nema nastupa na takmičenjima.").foregroundStyle(.secondary) }
            ForEach(rows) { row in
                Button { draft = row } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(row.title).font(.scoreHeading)
                            Spacer()
                            Image(systemName: "chevron.right")
                        }
                        Text(row.date, style: .date)
                        Text([row.location, row.discipline, row.category].filter { !$0.isEmpty }.joined(separator: " · "))
                            .font(.scoreBody)
                        switch row.status {
                        case .planned: Text("Planirano")
                        case .ongoing: Text("U toku")
                        case .finished: LabeledContent("Plasman", value: row.placement.isEmpty ? "—" : row.placement)
                        }
                        if row.status == .finished { AwardLabels(entry: row) }
                    }.padding().sportsSurface(radius: 16).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        if !isTablet || page == 2 {
            HStack {
                Button("Uvezi karijeru") { importing = true }
                Spacer()
                Button("Izvezi karijeru") {
                    do {
                        document = try CareerDocument(CareerArchive(profileID: player.id, entries: rows.map(\.portable)))
                        exporting = true
                    } catch { self.error = true }
                }.disabled(rows.isEmpty)
            }.buttonStyle(.bordered)
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                do {
                    let url = try result.get()
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    let archive = try JSONDecoder().decode(CareerArchive.self, from: Data(contentsOf: url))
                    let merged = try archive.merging(into: store.entries, for: player.id)
                    if merged.count == store.entries.count { noChanges = true }
                    else { pending = archive; confirmImport = true }
                } catch { self.error = true }
            }
            .confirmationDialog("Dodati nove nastupe? Postojeći zapisi ostaju nepromenjeni.", isPresented: $confirmImport, titleVisibility: .visible) {
                Button("Uvezi karijeru") {
                    guard let pending else { return }
                    do { try store.save(pending.merging(into: store.entries, for: player.id)) }
                    catch { self.error = true }
                }
            }
            NavigationLink {
                CareerCSVView(player: player).detailBack()
            } label: {
                Label("Uvoz iz CSV datoteke", systemImage: "tablecells.badge.ellipsis")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }.buttonStyle(.bordered)
            Text("JSON sadrži i imena protivnika. Uvoz je moguć samo za isti profil.").font(.scoreNote)
        }
    }
}

private struct CareerEditor: View {
    @State private var eventPage = 0
    @Environment(\.dismiss) private var dismiss
    @State var entry: CareerEntry
    @State private var original: CareerEntry?
    let existing: Bool
    let commit: (CareerEntry?) throws -> Void
    @State private var staging = AttachmentDraft()
    @State private var photo: PhotosPickerItem?
    @State private var picking = false
    @State private var preview: URL?
    @State private var fileError = false
    @State private var deleting = false
    @State private var failed = false

    var body: some View {
        ScreenStack {
            MatchForm(first: "Takmičenje", second: "Priznanja", stackInPortrait: false) {
                Section("Takmičenje") {
                    TextField("Naziv takmičenja", text: $entry.title)
                    DatePicker("Datum", selection: $entry.date, displayedComponents: .date)
                    TextField("Mesto", text: $entry.location)
                    TextField("Disciplina", text: $entry.discipline)
                    TextField("Kategorija", text: $entry.category)
                    Picker("Status", selection: $entry.status) {
                        Text("Planirano").tag(CareerEntry.Status.planned)
                        Text("U toku").tag(CareerEntry.Status.ongoing)
                        Text("Završeno").tag(CareerEntry.Status.finished)
                    }
                    TextField("Plasman", text: $entry.placement)
                    TextField("Sezona (podrazumevano godina)", text: Binding(
                        get: { entry.season ?? "" }, set: { entry.season = $0 }))
                }
            } trailing: {
                if isTablet {
                    Picker("Takmičenje", selection: $eventPage) {
                        Text("Priznanja").tag(0)
                        Text("Meč").tag(1)
                        Text("Prilozi").tag(2)
                    }.matchPicker()
                }
                if !isTablet || eventPage == 0 {
                    Section("Priznanja") {
                        ForEach(CareerAward.allCases, id: \.self) { award in
                            Toggle(isOn: Binding(get: { entry.awards?.contains(award) == true }, set: { enabled in
                                var values = entry.awards ?? []
                                if enabled { values.insert(award) } else { values.remove(award) }
                                entry.awards = values
                            })) { award.badge }
                        }
                        TextField("Uspeh ili priznanje", text: $entry.achievement)
                        if entry.status != .finished {
                            Text("Priznanja se prikazuju po završetku takmičenja.").font(.scoreNote)
                        }
                        TextField("Izvor rezultata", text: $entry.source)
                        ResultQRReader(source: $entry.source)
                    }
                }
                if !isTablet || eventPage == 1 {
                    ForEach($entry.matches) { $match in
                        Section("Meč") {
                            TextField("Protivnik", text: $match.opponent)
                            TextField("Faza ili grupa", text: $match.round)
                            TextField("Rezultat", text: $match.score)
                            Picker("Ishod za igrača", selection: $match.outcome) {
                                Text("Nije unet").tag(CareerMatch.Outcome?.none)
                                Text("Pobeda").tag(Optional(CareerMatch.Outcome.win))
                                Text("Poraz").tag(Optional(CareerMatch.Outcome.loss))
                                Text("Nerešeno").tag(Optional(CareerMatch.Outcome.draw))
                                Text("Bez igre").tag(Optional(CareerMatch.Outcome.walkover))
                            }
                            Button("Ukloni meč", role: .destructive) {
                                let id = match.id
                                entry.matches.removeAll { $0.id == id }
                            }
                        }
                    }
                    Button("Dodaj meč") { entry.matches.append(CareerMatch()) }
                }
                if !isTablet || eventPage == 2 {
                    Section {
                        ForEach(entry.attachments ?? []) { file in
                            HStack {
                                Button {
                                    if FileManager.default.fileExists(atPath: file.url.path) { preview = file.url }
                                    else { fileError = true }
                                } label: {
                                    Label(file.name, systemImage: file.kind == .pdf ? "doc.fill" : "photo")
                                }
                                Spacer()
                                Button("Ukloni prilog", systemImage: "trash", role: .destructive) {
                                    entry.attachments?.removeAll { $0.id == file.id }
                                }.labelStyle(.iconOnly)
                            }.buttonStyle(.borderless)
                        }
                        PhotosPicker(selection: $photo, matching: .images) {
                            Label("Dodaj fotografiju", systemImage: "photo.badge.plus")
                        }.disabled(photo != nil)
                        Button("Dodaj sliku ili PDF", systemImage: "paperclip") { picking = true }
                    } header: { Text("Prilozi") } footer: {
                        Text("Prilozi ostaju na uređaju i nisu deo JSON izvoza.")
                    }
                    if existing {
                        Button("Obriši nastup", role: .destructive) { deleting = true }
                    }
                }
            }.formStyle(.grouped).scrollContentBackground(.hidden).background { CareerBackground() }
            .quickLookPreview($preview)
            .fileImporter(isPresented: $picking, allowedContentTypes: [.pdf, .image]) { result in
                do {
                    let url = try result.get()
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    try attach(Data(contentsOf: url, options: .mappedIfSafe), name: url.lastPathComponent)
                } catch { fileError = true }
            }
            .task(id: photo) {
                guard let item = photo else { return }
                defer { if photo == item { photo = nil } }
                do {
                    guard let bytes = try await item.loadTransferable(type: Data.self) else { throw CocoaError(.fileReadCorruptFile) }
                    try Task.checkCancellation()
                    try attach(bytes, name: String(localized: "Fotografija"))
                } catch { if !Task.isCancelled { fileError = true } }
            }

            .alert("Prilog nije dostupan. Izaberi ispravnu sliku ili PDF.", isPresented: $fileError) {}
            .navigationTitle("Nastup")
            .onAppear { if original == nil { original = entry } }
            .toolbar {
                ToolbarItem(placement: .screenBack) { ScreenBack(fallback: "Otkaži", confirm: original != entry) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Sačuvaj") { save(entry) }.disabled(!entry.valid || photo != nil) }
            }
            .confirmationDialog("Obrisati nastup i sve njegove mečeve?", isPresented: $deleting, titleVisibility: .visible) {
                Button("Obriši nastup", role: .destructive) { save(nil) }
            }
            .alert("Nastup nije sačuvan.", isPresented: $failed) {}
        }.preferredColorScheme(.dark).interactiveDismissDisabled()
    }

    private func attach(_ bytes: Data, name: String) throws {
        let file = try CareerAttachment.store(bytes, name: name)
        staging.files.append(file)
        entry.attachments = (entry.attachments ?? []) + [file]
    }

    private func save(_ value: CareerEntry?) {
        do {
            try commit(value)
            staging.files.removeAll { value?.attachments?.contains($0) == true }
            dismiss()
        } catch { failed = true }
    }
}

struct CareerSummary {
    let finished: [CareerEntry]
    let highlights: [CareerEntry]
    var matchCount: Int { finished.reduce(0) { $0 + $1.matches.count } }

    init(rows: [CareerEntry], profileID: UUID) {
        finished = rows.filter { $0.profileID == profileID && $0.status == .finished }
            .sorted { $0.date > $1.date }
        highlights = finished.filter { !$0.distinctions.isEmpty }
    }
}

private struct CareerPlayerCard: View {
    let player: PlayerProfile
    let players: [PlayerProfile]
    let summary: CareerSummary
    @Binding var selected: UUID?
    @AppStorage private var nickname: String
    @AppStorage private var club: String
    @AppStorage private var country: String
    @State private var editing = false
    @State private var photo: PhotosPickerItem?
    @State private var draftPhoto: Data?
    @State private var photoFailed = false
    @State private var confirmDelete = false
    @State private var alias = ""
    @State private var team = ""
    @State private var nation = ""
    @Environment(\.dynamicTypeSize) private var typeSize

    init(player: PlayerProfile, players: [PlayerProfile], rows: [CareerEntry], selected: Binding<UUID?>) {
        self.player = player
        self.players = players
        summary = CareerSummary(rows: rows, profileID: player.id)
        _selected = selected
        let key = "career.card.\(player.id.uuidString)."
        _nickname = AppStorage(wrappedValue: "", key + "nickname")
        _club = AppStorage(wrappedValue: "", key + "club")
        _country = AppStorage(wrappedValue: "", key + "country")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Takmičarska kartica", systemImage: "person.text.rectangle")
                    .font(.caption.bold()).textCase(.uppercase).foregroundStyle(DartPalette.cream)
                Spacer()
                PlayerLogo(data: player.logoData, size: 48)
                Button {
                    draftPhoto = player.photoData
                    alias = nickname
                    team = club
                    nation = country
                    editing = true
                } label: {
                    Label("Uredi karticu", systemImage: "pencil").labelStyle(.iconOnly)
                        .frame(width: 44, height: 44).background(.white.opacity(0.12), in: Circle())
                }.buttonStyle(.plain)
            }
            Menu {
                ForEach(players) { item in
                    Button(item.name) { selected = item.id }
                }
            } label: {
                HStack(spacing: 14) {
                    ProfileAvatarView(profile: player, size: 66)
                        .padding(3).overlay(Circle().stroke(DartPalette.green, lineWidth: 2))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(player.name).font(.title2.bold())
                        if !nickname.isEmpty { Text("“" + nickname + "”").foregroundStyle(DartPalette.cream) }
                        if !club.isEmpty || !country.isEmpty {
                            Text([club, country].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.subheadline).foregroundStyle(.white.opacity(0.85))
                        }
                    }.multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityHint("Promeni igrača")
            Divider().overlay(.white.opacity(0.25))
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            layout {
                metric("Nastupi", summary.finished.count)
                metric("Mečevi", summary.matchCount)
                metric("Priznanja", summary.highlights.reduce(0) { $0 + $1.distinctions.count })
            }
            if let last = summary.highlights.first {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Poslednji uspeh", systemImage: "trophy.fill")
                        .font(.caption.bold()).foregroundStyle(DartPalette.cream)
                    AwardLabels(entry: last)
                    Text(last.title).font(.caption)
                }.frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12).background(.black.opacity(0.32), in: RoundedRectangle(cornerRadius: 12))
            }
        }
        .padding(18).foregroundStyle(.white)
        .background(LinearGradient(colors: [DartPalette.darkGreen, DartPalette.charcoal, DartPalette.ink, DartPalette.darkRed],
                                   startPoint: .topLeading, endPoint: .bottomTrailing).opacity(0.82), in: RoundedRectangle(cornerRadius: 22))
        .overlay(RoundedRectangle(cornerRadius: 22).stroke(DartPalette.cream.opacity(0.4)))
        .appScreen(isPresented: $editing) {
            ScreenStack {
                Form {
                    Section {
                        HStack {
                            ProfileAvatarView(profile: previewPlayer, size: 68)
                            PhotosPicker(selection: $photo, matching: .images) {
                                Label(draftPhoto == nil ? "Izaberi fotografiju" : "Promeni fotografiju", systemImage: "camera")
                            }
                        }
                        if draftPhoto != nil {
                            Button("Ukloni fotografiju", role: .destructive) { draftPhoto = nil }
                        }
                    } footer: { Text("Fotografija je zajednička za profil, karijeru i sportski CV.") }
                    .disabled(photo != nil)
                    Section {
                        TextField("Nadimak", text: $alias)
                        TextField("Klub", text: $team)
                        TextField("Država", text: $nation)
                    } header: { Text(player.name) } footer: {
                        Text("Podaci se čuvaju samo na ovom uređaju i ne ulaze u izvoz rezultata.")
                    }
                    Section {
                        Button("Obriši profil", systemImage: "trash", role: .destructive) { confirmDelete = true }
                    }
                }.formStyle(.grouped).scrollContentBackground(.hidden).background { CareerBackground() }.navigationTitle("Uredi karticu")
                .task(id: photo) {
                    guard let item = photo else { return }
                    defer { if photo == item { photo = nil } }
                    do {
                        guard let data = try await item.loadTransferable(type: Data.self),
                              let thumbnail = ProfileImageProcessor.thumbnail(from: data) else { throw CocoaError(.fileReadCorruptFile) }
                        try Task.checkCancellation()
                        draftPhoto = thumbnail
                    } catch { if !Task.isCancelled { photoFailed = true } }
                }
                .alert("Fotografiju nije moguće učitati.", isPresented: $photoFailed) {}
                .alert("Obrisati profil?", isPresented: $confirmDelete) {
                    Button("Obriši profil", role: .destructive) {
                        editing = false
                        PlayerProfileStore.shared.delete(id: player.id)
                        selected = nil
                    }
                    Button("Otkaži", role: .cancel) {}
                } message: {
                    Text("Profil: \(player.name)\nProfil će biti uklonjen iz Profila i Karijere. Istorija ostaje sačuvana. Karijera i prilozi ostaju na uređaju. Za ponovni pristup pre brisanja sačuvaj profil putem opcije Podeli profil.")
                }
                .toolbar {
                    ToolbarItem(placement: .screenBack) { ScreenBack(fallback: "Otkaži", confirm: alias != nickname || team != club || nation != country || draftPhoto != player.photoData) { editing = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Sačuvaj") {
                            if draftPhoto != player.photoData {
                                PlayerProfileStore.shared.setPhoto(draftPhoto, for: player.id)
                            }
                            nickname = alias.trimmingCharacters(in: .whitespacesAndNewlines)
                            club = team.trimmingCharacters(in: .whitespacesAndNewlines)
                            country = nation.trimmingCharacters(in: .whitespacesAndNewlines)
                            editing = false
                        }.disabled(photo != nil)
                    }
                }
            }.preferredColorScheme(.dark).presentationDetents([.large])
        }
    }

    private var previewPlayer: PlayerProfile {
        var preview = player
        preview.photoData = draftPhoto
        return preview
    }

    private func metric(_ title: LocalizedStringKey, _ count: Int) -> some View {
        VStack(spacing: 4) {
            Text(count, format: .number).font(.title2.bold()).monospacedDigit()
            Text(title).font(.caption).multilineTextAlignment(.center)
        }.frame(maxWidth: .infinity).accessibilityElement(children: .combine)
    }
}

struct CareerBackground: View {
    var body: some View {
        GeometryReader { area in
            Image("CareerBackdrop").resizable().scaledToFill()
                .frame(width: area.size.width, height: area.size.height)
                .clipped().overlay(.black.opacity(0.48))
        }.ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
}

nonisolated enum CareerAward: String, Codable, CaseIterable {
    case trophy, gold, silver, bronze, other

    @MainActor var badge: some View {
        let style: (LocalizedStringKey, String, Color)
        switch self {
        case .trophy: style = ("Trofej", "trophy.fill", DartPalette.cream)
        case .gold: style = ("Zlatna medalja", "medal.fill", .yellow)
        case .silver: style = ("Srebrna medalja", "medal.fill", Color(white: 0.84))
        case .bronze: style = ("Bronzana medalja", "medal.fill", Color(red: 0.94, green: 0.59, blue: 0.32))
        case .other: style = ("Posebno priznanje", "rosette", DartPalette.green)
        }
        return Label { Text(style.0) } icon: {
            Image(systemName: style.1).foregroundStyle(style.2)
                .padding(6).background(DartPalette.ink, in: Circle())
        }
    }
}

private struct AwardLabels: View {
    let entry: CareerEntry
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(entry.distinctions, id: \.self) { award in
                award.badge.font(.subheadline.bold())
            }
            if !entry.achievement.isEmpty { Text(entry.achievement).font(.subheadline) }
        }
    }
}

private struct TrophyRoom: View {
    let player: PlayerProfile
    @ObservedObject private var store = CareerStore.shared
    @State private var season: String?
    @State private var event: String?

    var body: some View {
        let all = CareerSummary(rows: store.entries, profileID: player.id).highlights
        let seasons = Set(all.map(\.seasonName)).sorted { $0.localizedStandardCompare($1) == .orderedDescending }
        let inSeason = all.filter { season == nil || $0.seasonName == season }
        let events = Set(inSeason.map(\.title)).sorted()
        let visible = inSeason.filter { event == nil || $0.title == event }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        ProfileAvatarView(profile: player, size: 42)
                        Text(player.name).font(.title2.bold())
                    }
                    if !all.isEmpty {
                        Picker("Sezona", selection: $season) {
                            Text("Sve sezone").tag(String?.none)
                            ForEach(seasons, id: \.self) { Text($0).tag(Optional($0)) }
                        }.onChange(of: season) { _, _ in event = nil }
                        Picker("Takmičenje", selection: $event) {
                            Text("Sva takmičenja").tag(String?.none)
                            ForEach(events, id: \.self) { Text($0).tag(Optional($0)) }
                        }
                    } else {
                        Text("Dodaj priznanje u završenom nastupu da bi se prikazalo ovde.")
                    }
                }.pickerStyle(.menu).tint(DartPalette.cream)
                    .frame(maxWidth: .infinity, alignment: .leading).padding()
                    .background(.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 18))
                ForEach(seasons, id: \.self) { name in
                    let entries = visible.filter { $0.seasonName == name }
                    if !entries.isEmpty {
                        Text(name).font(.title2.bold()).foregroundStyle(DartPalette.cream)
                            .shadow(radius: 3).accessibilityAddTraits(.isHeader)
                        ForEach(entries) { entry in
                            VStack(alignment: .leading, spacing: 8) {
                                Text(entry.title).font(.scoreHeading)
                                Text(entry.date, style: .date).font(.scoreNote)
                                let detail = [entry.location, entry.discipline, entry.category].filter { !$0.isEmpty }
                                if !detail.isEmpty { Text(detail.joined(separator: " · ")).font(.scoreBody) }
                                AwardLabels(entry: entry)
                                if !entry.placement.isEmpty { LabeledContent("Plasman", value: entry.placement) }
                            }.frame(maxWidth: .infinity, alignment: .leading).padding()
                                .background(.black.opacity(0.68), in: RoundedRectangle(cornerRadius: 18))
                                .overlay(RoundedRectangle(cornerRadius: 18).stroke(DartPalette.gold.opacity(0.5)))
                        }
                    }
                }
            }.frame(maxWidth: desktopSize(620, mac: 940)).padding()
        }.background { CareerBackground() }
            .navigationTitle("Vitrina trofeja i medalja")
            .environment(\.colorScheme, .dark)
    }
}

struct CareerTotals {
    let events: Int
    let awards: Int
    let matches: Int
    let wins: Int
    let losses: Int
    let draws: Int
    let walkovers: Int
    var unknown: Int { matches - wins - losses - draws - walkovers }
    var winRate: Double? {
        let played = wins + losses + draws
        return played > 0 ? Double(wins) / Double(played) : nil
    }

    init(_ rows: [CareerEntry]) {
        let finished = rows.filter { $0.status == .finished }
        events = finished.count
        awards = finished.reduce(0) { $0 + $1.distinctions.count }
        let results = finished.flatMap(\.matches)
        matches = results.count
        wins = results.filter { $0.outcome == .win }.count
        losses = results.filter { $0.outcome == .loss }.count
        draws = results.filter { $0.outcome == .draw }.count
        walkovers = results.filter { $0.outcome == .walkover }.count
    }
}

struct CareerTrendPoint: Identifiable {
    let id: Int
    let title: String
    let date: Date?
    let totals: CareerTotals

    static func series(_ rows: [CareerEntry], season: String?) -> [Self] {
        let ordered = rows.filter { $0.status == .finished }.sorted {
            $0.date == $1.date ? $0.id.uuidString < $1.id.uuidString : $0.date < $1.date
        }
        if let season {
            return ordered.filter { $0.seasonName == season }.enumerated().map { i, row in
                Self(id: i + 1, title: row.title, date: row.date, totals: CareerTotals([row]))
            }
        }
        let groups = Dictionary(grouping: ordered, by: \.seasonName)
        var seen = Set<String>()
        return ordered.map(\.seasonName).filter { seen.insert($0).inserted }.enumerated().map { i, name in
            Self(id: i + 1, title: name, date: nil, totals: CareerTotals(groups[name] ?? []))
        }
    }
}

private struct SeasonDashboard: View {
    @State private var seasonPage = 0
    let player: PlayerProfile
    @ObservedObject private var store = CareerStore.shared
    @State private var season: String?

    var body: some View {
        let rows = CareerSummary(rows: store.entries, profileID: player.id).finished
        let seasons = CareerTrendPoint.series(rows, season: nil)
        let points = season == nil ? seasons : CareerTrendPoint.series(rows, season: season)
        let totals = CareerTotals(rows.filter { season == nil || $0.seasonName == season })
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if isTablet && !points.isEmpty {
                    Picker("Sezona", selection: $seasonPage) {
                        Text("Statistika").tag(0)
                        Text("Napredak").tag(1)
                        Text("Nastupi").tag(2)
                    }.matchPicker()
                }
                if !isTablet || seasonPage == 0 || points.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            ProfileAvatarView(profile: player, size: 44)
                            Text(player.name).font(.title2.bold())
                        }
                        if rows.isEmpty {
                            Text("Za prikaz statistike završi prvi nastup.")
                        } else {
                            Picker("Sezona", selection: $season) {
                                Text("Sve sezone").tag(String?.none)
                                ForEach(seasons.reversed()) { item in Text(item.title).tag(Optional(item.title)) }
                            }.pickerStyle(.menu).tint(DartPalette.cream)
                            LabeledContent("Procenat pobeda", value: rate(totals)).font(.scoreHeading)
                            Divider()
                            LabeledContent("Nastupi", value: totals.events.formatted())
                            LabeledContent("Priznanja", value: totals.awards.formatted())
                            LabeledContent("Mečevi", value: totals.matches.formatted())
                            LabeledContent("Pobede", value: totals.wins.formatted())
                            LabeledContent("Porazi", value: totals.losses.formatted())
                            LabeledContent("Nerešeni mečevi", value: totals.draws.formatted())
                            if totals.walkovers > 0 { LabeledContent("Bez igre", value: totals.walkovers.formatted()) }
                            if totals.unknown > 0 { LabeledContent("Nepoznat ishod", value: totals.unknown.formatted()) }
                            Text("Samo završeni nastupi. Procenat pobeda uključuje pobede, poraze i nerešene mečeve.")
                                .font(.scoreNote).foregroundStyle(.secondary)
                        }
                    }.padding().frame(maxWidth: .infinity, alignment: .leading)
                        .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 18))
                }
                if !points.isEmpty {
                    if !isTablet || seasonPage == 1 { charts(points) }
                    if !isTablet || seasonPage == 2 {
                        ForEach(points) { point in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(verbatim: "\(point.id).").foregroundStyle(DartPalette.cream)
                                    Text(point.title).bold()
                                }
                                if let date = point.date { Text(date, style: .date) }
                                else { LabeledContent("Nastupi", value: point.totals.events.formatted()) }
                                LabeledContent("Mečevi", value: point.totals.matches.formatted())
                                LabeledContent("Procenat pobeda", value: rate(point.totals))
                                LabeledContent("Priznanja", value: point.totals.awards.formatted())
                            }.padding().background(.black.opacity(0.74), in: RoundedRectangle(cornerRadius: 16))
                        }
                    }
                }
            }.padding().frame(maxWidth: desktopSize(620, mac: 940))
        }.background { CareerBackground() }
            .navigationTitle("Statistika po sezonama")
            .environment(\.colorScheme, .dark)
    }

    private func rate(_ totals: CareerTotals) -> String {
        totals.winRate?.formatted(.percent.precision(.fractionLength(0...1))) ?? "—"
    }

    private func charts(_ points: [CareerTrendPoint]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if season == nil { Text("Poređenje sezona").font(.scoreHeading) }
            else { Text("Napredak po nastupima").font(.scoreHeading) }
            Text("Procenat pobeda").font(.scoreBody.bold())
            if points.contains(where: { $0.totals.winRate != nil }) {
                Chart(points) { point in
                    if let value = point.totals.winRate {
                        PointMark(x: .value("Redni broj", point.id), y: .value("Procenat pobeda", value))
                            .symbolSize(65).foregroundStyle(DartPalette.green)
                            .accessibilityLabel(Text(point.title)).accessibilityValue(Text(rate(point.totals)))
                        if point.id > 1, let previous = points[point.id - 2].totals.winRate {
                            LineMark(x: .value("Redni broj", point.id - 1), y: .value("Procenat pobeda", previous),
                                     series: .value("Redni broj", point.id)).foregroundStyle(DartPalette.green)
                            LineMark(x: .value("Redni broj", point.id), y: .value("Procenat pobeda", value),
                                     series: .value("Redni broj", point.id)).foregroundStyle(DartPalette.green)
                        }
                    }
                }.chartYScale(domain: 0.0...1.0).chartYAxis { AxisMarks(format: FloatingPointFormatStyle<Double>.Percent()) }
                    .chartXScale(domain: 0.5...(Double(points.count) + 0.5))
                    .chartXAxis { AxisMarks(values: Array(stride(from: 1, through: points.count, by: max(1, (points.count + 5) / 6)))) }
                    .frame(height: 150)
            } else {
                Text("Unesi ishod u detaljima meča za prikaz procenta pobeda.").font(.scoreNote)
            }
            Text("Priznanja").font(.scoreBody.bold())
            Chart(points) { point in
                BarMark(x: .value("Redni broj", point.id), y: .value("Priznanja", point.totals.awards), width: .ratio(0.55))
                    .foregroundStyle(DartPalette.gold.gradient).cornerRadius(4)
                    .accessibilityLabel(Text(point.title))
            }.chartXScale(domain: 0.5...(Double(points.count) + 0.5))
                .chartXAxis { AxisMarks(values: Array(stride(from: 1, through: points.count, by: max(1, (points.count + 5) / 6)))) }
                .chartYAxis { AxisMarks(values: .stride(by: Double(max(1, (points.map(\.totals.awards).max() ?? 0) / 4)))) }
                .frame(height: 130)
            Text("Brojevi na grafikonu odgovaraju redovima ispod.").font(.scoreNote)
        }.padding().background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 18))
    }
}

nonisolated struct CareerAttachment: Identifiable, Codable, Hashable {
    enum Kind: String, Codable { case pdf, jpg, png, heic, gif, tiff, webp }
    let id: UUID
    let name: String
    let kind: Kind

    var url: URL {
        URL.applicationSupportDirectory.appending(path: "DartScoreUltima/Attachments")
            .appending(path: id.uuidString).appendingPathExtension(kind.rawValue)
    }

    static func store(_ data: Data, name: String) throws -> Self {
        let kind: Kind
        if data.starts(with: Data("%PDF-".utf8)),
           let provider = CGDataProvider(data: data as CFData),
           let pdf = CGPDFDocument(provider), pdf.numberOfPages > 0 {
            kind = .pdf
        } else if let image = CGImageSourceCreateWithData(data as CFData, nil),
                  let type = CGImageSourceGetType(image),
                  let ext = UTType(type as String)?.preferredFilenameExtension,
                  let supported = Kind(rawValue: ext), supported != .pdf,
                  CGImageSourceGetCount(image) > 0 {
            kind = supported
        } else { throw CocoaError(.fileReadCorruptFile) }
        let file = CareerAttachment(id: UUID(), name: name, kind: kind)
        try FileManager.default.createDirectory(at: file.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file.url, options: .atomic)
        return file
    }
}

private nonisolated final class AttachmentDraft {
    var files: [CareerAttachment] = []
    deinit {
        for file in files { try? FileManager.default.removeItem(at: file.url) }
    }
}
