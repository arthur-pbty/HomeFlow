import HomeFlowCore
import SwiftUI

/// « Qui doit faire quoi ? » : tâches du jour et en retard, par membre.
struct WhoDoesWhatView: View {
    @Environment(HomeStore.self) private var store

    var body: some View {
        if let snapshot = store.snapshot {
            let todo = snapshot.orderedItems.filter { $0.status.needsAction }
            let upcoming = snapshot.upcoming(days: 7)
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("AUJOURD'HUI").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    ForEach(snapshot.activeMembers) { member in
                        memberBlock(member, items: todo.filter { $0.evaluation.responsibility == .member(member.id) })
                    }
                    let shared = todo.filter { $0.evaluation.responsibility == .everyone }
                    if !shared.isEmpty { group("Tout le monde", symbol: "person.3", items: shared) }
                    let orphan = todo.filter { $0.evaluation.responsibility == .unassigned }
                    if !orphan.isEmpty { group("Sans responsable", symbol: "person.crop.circle.badge.questionmark", items: orphan) }

                    let turns = upcoming.filter { $0.definition.assignmentMode == .rotation }
                    if !turns.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionTitle(title: "Prochains tours")
                            ForEach(turns) { item in
                                if let name = item.responsibleName {
                                    Text("C'est au tour de **\(name)** de nettoyer « \(item.name) » \(Formatters.dueText(item.dueDate).lowercased()).")
                                        .font(.subheadline)
                                }
                            }
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()
                    }
                }
                .padding(Metrics.gutter)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Qui doit faire quoi ?")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink(value: FamilyRoute.assignments) { Label("Répartition", systemImage: "person.2.badge.gearshape") }
                }
            }
        }
    }

    private func memberBlock(_ member: HomeSnapshot.MemberInfo, items: [HomeSnapshot.ItemInfo]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            NavigationLink(value: FamilyRoute.member(member.id)) {
                HStack(spacing: 10) {
                    MemberAvatar(member: member, size: 30)
                    Text(member.name).font(.headline)
                    Spacer()
                    Text(items.isEmpty ? "Rien aujourd'hui" : "\(items.count) tâche\(items.count > 1 ? "s" : "")")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                }
            }
            .buttonStyle(.plain)
            ForEach(items) { ItemRow(item: $0) }
        }
    }

    private func group(_ title: String, symbol: String, items: [HomeSnapshot.ItemInfo]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(title, systemImage: symbol).font(.headline)
            ForEach(items) { ItemRow(item: $0) }
        }
    }
}

/// Fiche d'un membre : ses tâches, ses tours à venir, son historique.
struct MemberDetailView: View {
    @Environment(HomeStore.self) private var store
    var memberID: UUID

    var body: some View {
        if let snapshot = store.snapshot, let member = snapshot.member(memberID) {
            let mine = snapshot.orderedItems.filter { $0.evaluation.responsibility == .member(memberID) && $0.status != .disabled }
            let logs = snapshot.logs(forMember: memberID)
            List {
                Section {
                    HStack(spacing: 14) {
                        MemberAvatar(member: member, size: 56)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(member.name).font(.title2.weight(.bold))
                            Text("\(member.role.label)\(member.isActive ? "" : " · inactif")").foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Ses tâches (\(mine.count))") {
                    if mine.isEmpty { Text("Aucune tâche attribuée.").foregroundStyle(.secondary) }
                    ForEach(mine) { item in
                        NavigationLink(value: ItemRoute(id: item.id)) {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.definition.assignmentMode == .rotation ? "C'est au tour de \(member.name) : \(item.name)" : item.name)
                                    Text("\(item.roomName) · \(item.definition.frequency.label)").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                StatusBadge(status: item.status, text: Formatters.dueText(item.dueDate))
                            }
                        }
                    }
                }
                Section("Nettoyages effectués (\(logs.count))") {
                    if logs.isEmpty { Text("Pas encore de nettoyage.").foregroundStyle(.secondary) }
                    ForEach(logs.prefix(30)) { LogRow(log: $0, snapshot: snapshot) }
                }
            }
            .navigationTitle(member.name)
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: ItemRoute.self) { ItemDetailView(itemID: $0.id) }
        }
    }
}

/// Gestion des membres du foyer.
struct MembersView: View {
    @Environment(HomeStore.self) private var store
    @State private var editing: MemberEditorSheet.Target?
    @State private var memberToDelete: HomeSnapshot.MemberInfo?

    var body: some View {
        if let snapshot = store.snapshot {
            List {
                Section {
                    ForEach(snapshot.members) { member in
                        Button { if snapshot.canManage { editing = .edit(member.id) } } label: {
                            HStack(spacing: 12) {
                                MemberAvatar(member: member, size: 36)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(member.name).foregroundStyle(member.isActive ? .primary : .secondary)
                                        if member.id == snapshot.deviceMemberID {
                                            Text("cet iPhone").font(.caption2.weight(.semibold)).padding(.horizontal, 6).padding(.vertical, 2)
                                                .background(Color.accentColor.opacity(0.15), in: .capsule)
                                        }
                                    }
                                    Text(member.isActive ? member.role.label : "Inactif").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                        .swipeActions {
                            if snapshot.canManage {
                                Button("Supprimer", systemImage: "trash", role: .destructive) { memberToDelete = member }
                                Button(member.isActive ? "Désactiver" : "Réactiver", systemImage: member.isActive ? "pause" : "play") {
                                    store.setMemberActive(member.id, !member.isActive)
                                }
                                .tint(.orange)
                            }
                        }
                    }
                    .onMove { from, to in
                        var ids = snapshot.members.map(\.id)
                        ids.move(fromOffsets: from, toOffset: to)
                        store.reorderMembers(ids)
                    }
                    .moveDisabled(!snapshot.canManage)
                } footer: {
                    Text("Un membre inactif n'apparaît plus dans les rotations, sans perdre son historique.")
                }
                if snapshot.canManage {
                    Section {
                        Button("Ajouter un membre", systemImage: "person.badge.plus") { editing = .create }
                    }
                }
                Section {
                    NavigationLink(value: FamilyRoute.assignments) {
                        Label("Répartition des tâches", systemImage: "person.2.badge.gearshape")
                    }
                }
            }
            .navigationTitle("Membres")
            .toolbar { if snapshot.canManage { EditButton() } }
            .sheet(item: $editing) { MemberEditorSheet(target: $0) }
            .confirmationDialog("Supprimer \(memberToDelete?.name ?? "") ?", isPresented: Binding(get: { memberToDelete != nil }, set: { if !$0 { memberToDelete = nil } }), titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) {
                    if let id = memberToDelete?.id { store.deleteMember(id) }
                    memberToDelete = nil
                }
            } message: {
                Text("Ses tâches attribuées deviennent communes et il quitte les rotations. Son historique reste visible. Pour une absence temporaire, préférez « Désactiver ».")
            }
        }
    }
}

/// Création / modification d'un membre.
struct MemberEditorSheet: View {
    enum Target: Identifiable, Hashable {
        case create
        case edit(UUID)
        var id: String {
            switch self {
            case .create: "create"
            case .edit(let id): id.uuidString
            }
        }
    }

    @Environment(HomeStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var target: Target

    @State private var name = ""
    @State private var color: PaletteColor = .ocean
    @State private var symbol: String?
    @State private var role: MemberRole = .member
    @State private var isActive = true
    @State private var loaded = false

    static let avatarSymbols = ["person.fill", "figure.child", "star.fill", "heart.fill", "leaf.fill", "pawprint.fill", "moon.fill", "sun.max.fill", "bolt.fill", "music.note"]

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        MemberAvatar(member: .init(id: UUID(), name: name.isEmpty ? "?" : name, color: color, avatarSymbol: symbol, isActive: true, role: role, sortOrder: 0), size: 72)
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
                Section("Prénom ou nom affiché") {
                    TextField("Ex. : Alice", text: $name).textContentType(.givenName)
                }
                Section("Couleur") { ColorPalettePicker(selection: $color) }
                Section("Avatar") {
                    Picker("Avatar", selection: $symbol) {
                        Text("Initiales").tag(String?.none)
                        ForEach(Self.avatarSymbols, id: \.self) { Label($0, systemImage: $0).labelStyle(.iconOnly).tag(String?.some($0)) }
                    }
                    .pickerStyle(.navigationLink)
                }
                Section {
                    Picker("Rôle", selection: $role) {
                        ForEach(MemberRole.allCases) { Text($0.label).tag($0) }
                    }
                    Toggle("Actif", isOn: $isActive)
                } footer: {
                    Text("Un administrateur peut gérer les membres, les pièces et le partage du foyer.")
                }
            }
            .navigationTitle(target == .create ? "Nouveau membre" : "Modifier le membre")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler", systemImage: "xmark", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer", systemImage: "checkmark") {
                        switch target {
                        case .create: store.addMember(name: name, color: color, avatarSymbol: symbol, role: role)
                        case .edit(let id): store.updateMember(id, name: name, color: color, avatarSymbol: symbol, role: role, isActive: isActive)
                        }
                        dismiss()
                    }
                    .disabled(name.trimmed.isEmpty)
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                if case .edit(let id) = target, let member = store.snapshot?.member(id) {
                    name = member.name
                    color = member.color
                    symbol = member.avatarSymbol
                    role = member.role
                    isActive = member.isActive
                } else {
                    let used = Set(store.snapshot?.members.map(\.color) ?? [])
                    color = PaletteColor.allCases.first { !used.contains($0) } ?? .ocean
                }
            }
        }
    }
}

/// Répartition des tâches : qui s'occupe de chaque élément.
struct AssignmentBoardView: View {
    @Environment(HomeStore.self) private var store

    var body: some View {
        if let snapshot = store.snapshot {
            List {
                ForEach(snapshot.rooms) { room in
                    let items = snapshot.items(in: room.id).filter { $0.status != .disabled }
                    if !items.isEmpty {
                        Section(room.name) {
                            ForEach(items) { item in
                                HStack {
                                    Text(item.name)
                                    Spacer()
                                    assignmentMenu(item, snapshot: snapshot)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Répartition")
            .overlay {
                if snapshot.orderedItems.isEmpty {
                    ContentUnavailableView("Aucun élément", systemImage: "list.bullet", description: Text("Ajoutez des éléments dans vos pièces pour les répartir."))
                }
            }
        }
    }

    private func assignmentMenu(_ item: HomeSnapshot.ItemInfo, snapshot: HomeSnapshot) -> some View {
        Menu {
            Button("Tout le monde", systemImage: "person.3") { store.setAssignment(item.id, mode: .everyone) }
            Button("Rotation", systemImage: "arrow.triangle.2.circlepath") { store.setAssignment(item.id, mode: .rotation) }
            Section("Personne désignée") {
                ForEach(snapshot.activeMembers) { member in
                    Button(member.name) { store.setAssignment(item.id, mode: .designated, designated: member.id) }
                }
            }
        } label: {
            HStack(spacing: 6) {
                switch item.definition.assignmentMode {
                case .everyone:
                    Text("Tout le monde")
                case .designated:
                    Text(item.responsibleName ?? "À choisir")
                case .rotation:
                    Image(systemName: "arrow.triangle.2.circlepath")
                    Text(item.responsibleName.map { "Rotation · \($0)" } ?? "Rotation")
                }
            }
            .font(.subheadline)
        }
        .accessibilityLabel("Attribution de \(item.name)")
    }
}

/// Association du profil familial à cet appareil.
struct DeviceMemberPicker: View {
    @Environment(HomeStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.snapshot?.activeMembers ?? []) { member in
                        Button {
                            store.setDeviceMember(member.id)
                            Task { await AppServices.shared.rescheduleNotifications() }
                            dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                MemberAvatar(member: member, size: 34)
                                Text(member.name).foregroundStyle(.primary)
                                Spacer()
                                if member.id == store.snapshot?.deviceMemberID {
                                    Image(systemName: "checkmark").foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                } footer: {
                    Text("Cet iPhone recevra uniquement les rappels de ce profil (et ceux des tâches communes si vous le souhaitez). Le choix reste sur cet appareil.")
                }
            }
            .navigationTitle("Qui êtes-vous ?")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer", systemImage: "xmark") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
