import HomeFlowCore
import SwiftUI

/// Tableau de bord : vision immédiate de l'entretien de la maison.
struct HomeView: View {
    @Environment(HomeStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(DevicePreferences.self) private var preferences
    @Environment(NotificationManager.self) private var notifications

    @State private var path = NavigationPath()
    @State private var addSheet: AddSheet?
    @State private var showMemberPicker = false

    enum AddSheet: Identifiable {
        case room
        case item(ItemKind)
        var id: String {
            switch self {
            case .room: "room"
            case .item(let kind): "item-\(kind.rawValue)"
            }
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                if let snapshot = store.snapshot {
                    VStack(alignment: .leading, spacing: 24) {
                        header(snapshot)
                        if snapshot.isFamily && snapshot.deviceMemberID == nil && !snapshot.members.isEmpty {
                            identityPrompt
                        }
                        if notifications.authorization == .notDetermined && !snapshot.orderedItems.isEmpty {
                            NotificationPrimerCard()
                        }
                        SummaryCard(snapshot: snapshot)
                        if snapshot.orderedItems.isEmpty {
                            emptyState(snapshot)
                        } else {
                            sections(snapshot)
                        }
                    }
                    .padding(.horizontal, Metrics.gutter)
                    .padding(.bottom, 32)
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Accueil")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .navigationDestination(for: ItemRoute.self) { ItemDetailView(itemID: $0.id) }
            .navigationDestination(for: RoomRoute.self) { RoomDetailView(roomID: $0.id) }
            .navigationDestination(for: FamilyRoute.self) { route in
                switch route {
                case .whoDoesWhat: WhoDoesWhatView()
                case .members: MembersView()
                case .assignments: AssignmentBoardView()
                case .member(let id): MemberDetailView(memberID: id)
                }
            }
            .sheet(item: $addSheet) { sheet in
                switch sheet {
                case .room: NewRoomFlow()
                case .item(let kind): QuickAddItemSheet(kind: kind)
                }
            }
            .sheet(isPresented: $showMemberPicker) { DeviceMemberPicker() }
            .refreshable { await AppServices.shared.becameActive() }
            .onChange(of: router.itemToOpen) { _, id in
                guard let id else { return }
                path.append(ItemRoute(id: id))
                router.itemToOpen = nil
            }
        }
    }

    // MARK: - En-tête

    private func header(_ snapshot: HomeSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(Formatters.day(snapshot.generatedAt).capitalized(with: .current))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            Text(greeting(snapshot))
                .font(.largeTitle.weight(.bold))
                .fontDesign(.rounded)
            Label(snapshot.household.name, systemImage: snapshot.isFamily ? "person.3.fill" : "house.fill")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
    }

    private func greeting(_ snapshot: HomeSnapshot) -> String {
        let hour = Calendar.current.component(.hour, from: snapshot.generatedAt)
        let hello = hour >= 18 || hour < 5 ? "Bonsoir" : "Bonjour"
        let name = snapshot.deviceMember?.name ?? preferences.userFirstName
        return name.isEmpty ? hello : "\(hello) \(name)"
    }

    private var identityPrompt: some View {
        Button { showMemberPicker = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "person.crop.circle.badge.questionmark").font(.title2).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Qui utilise cet iPhone ?").font(.headline)
                    Text("Associez votre profil pour recevoir uniquement vos rappels.").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
            }
            .padding(16)
            .card()
        }
        .buttonStyle(.plain)
    }

    // MARK: - Sections

    @ViewBuilder private func sections(_ snapshot: HomeSnapshot) -> some View {
        let overdue = snapshot.overdue
        let today = snapshot.dueToday + snapshot.snoozed.filter { Calendar.current.isDateInToday($0.dueDate ?? .distantFuture) }
        let upcoming = snapshot.upcoming(days: 7).filter { !Calendar.current.isDateInToday($0.dueDate ?? .distantFuture) }

        if snapshot.isFamily {
            NavigationLink(value: FamilyRoute.whoDoesWhat) {
                HStack {
                    Label("Qui doit faire quoi ?", systemImage: "person.2.wave.2")
                        .font(.headline)
                    Spacer()
                    HStack(spacing: -6) {
                        ForEach(snapshot.activeMembers.prefix(4)) { MemberAvatar(member: $0, size: 26) }
                    }
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
                .padding(16)
                .card()
            }
            .buttonStyle(.plain)
        }

        if !overdue.isEmpty {
            itemSection("En retard", items: overdue, tint: .red)
        }
        if !today.isEmpty {
            itemSection("À faire aujourd'hui", items: today, tint: .primary)
        } else if overdue.isEmpty {
            ContentUnavailableView {
                Label("Rien à faire aujourd'hui", systemImage: "sparkles")
            } description: {
                Text("Tout est à jour. Profitez-en !")
            }
            .card()
        }
        if !snapshot.doneToday.isEmpty {
            DisclosureGroup {
                VStack(spacing: 8) {
                    ForEach(snapshot.doneToday) { ItemRow(item: $0) }
                }
                .padding(.top, 8)
            } label: {
                SectionTitle(title: "Terminées aujourd'hui", count: snapshot.doneToday.count, tint: .green)
            }
            .tint(.secondary)
        }
        if !upcoming.isEmpty {
            itemSection("À venir", items: Array(upcoming.prefix(8)), tint: .primary)
        }
    }

    private func itemSection(_ title: String, items: [HomeSnapshot.ItemInfo], tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: title, count: items.count, tint: tint)
            LazyVStack(spacing: 8) {
                ForEach(items) { ItemRow(item: $0) }
            }
        }
    }

    @ViewBuilder private func emptyState(_ snapshot: HomeSnapshot) -> some View {
        ContentUnavailableView {
            Label(snapshot.rooms.isEmpty ? "Ajoutez vos pièces" : "Ajoutez des éléments", systemImage: "house")
        } description: {
            Text(snapshot.rooms.isEmpty
                 ? "Commencez par une pièce : HomeFlow vous proposera les éléments à entretenir."
                 : "Ouvrez une pièce pour y ajouter ce qu'il faut nettoyer.")
        } actions: {
            Button(snapshot.rooms.isEmpty ? "Ajouter une pièce" : "Voir les pièces") {
                if snapshot.rooms.isEmpty { addSheet = .room } else { router.selectedTab = .rooms }
            }
            .buttonStyle(.borderedProminent)
        }
        .card()
    }

    // MARK: - Barre d'outils

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            HouseholdMenu()
        }
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button("Nouvelle pièce", systemImage: "square.grid.2x2") { addSheet = .room }
                Button("Élément à nettoyer", systemImage: "sparkles") { addSheet = .item(.object) }
                Button("Tâche générale", systemImage: "checklist") { addSheet = .item(.task) }
            } label: {
                Label("Ajouter", systemImage: "plus")
            }
            .accessibilityLabel("Ajouter")
        }
    }
}

/// Carte de synthèse : retards, aujourd'hui, terminées, progression.
struct SummaryCard: View {
    var snapshot: HomeSnapshot

    var body: some View {
        let progress = snapshot.progress
        HStack(spacing: 20) {
            ZStack {
                ProgressRing(progress: progress.ratio, lineWidth: 9, tint: progress.remaining == 0 ? .green : .accentColor)
                VStack(spacing: 0) {
                    Text("\(Int((progress.ratio * 100).rounded()))")
                        .font(.title2.weight(.bold).monospacedDigit())
                        .fontDesign(.rounded)
                    Text("%").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                }
                .accessibilityHidden(true)
            }
            .frame(width: 84, height: 84)

            VStack(alignment: .leading, spacing: 8) {
                metric(snapshot.overdue.count, "en retard", .red)
                metric(snapshot.dueToday.count, "aujourd'hui", .orange)
                metric(progress.done, progress.done > 1 ? "terminées" : "terminée", .green)
            }
            Spacer(minLength: 0)
        }
        .padding(18)
        .card()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Progression du jour : \(Int((progress.ratio * 100).rounded())) %. \(snapshot.overdue.count) en retard, \(snapshot.dueToday.count) aujourd'hui, \(progress.done) terminées.")
    }

    private func metric(_ value: Int, _ label: String, _ color: Color) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text("\(value)").font(.headline.monospacedDigit())
            Text(label).font(.subheadline).foregroundStyle(.secondary)
        }
    }
}

/// Explique l'intérêt des rappels avant de demander l'autorisation.
struct NotificationPrimerCard: View {
    @Environment(NotificationManager.self) private var notifications
    @Environment(DevicePreferences.self) private var preferences

    var body: some View {
        if !preferences.hasSeenNotificationPrimer {
            VStack(alignment: .leading, spacing: 12) {
                Label("Recevoir les rappels", systemImage: "bell.badge").font(.headline)
                Text("HomeFlow vous prévient quand un élément doit être nettoyé, avec un résumé du jour. Les rappels sont créés sur votre iPhone, sans serveur.")
                    .font(.subheadline).foregroundStyle(.secondary)
                HStack {
                    Button("Activer") {
                        Task {
                            await notifications.requestAuthorization()
                            preferences.hasSeenNotificationPrimer = true
                            await AppServices.shared.rescheduleNotifications()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    Button("Plus tard") { preferences.hasSeenNotificationPrimer = true }
                        .buttonStyle(.bordered)
                }
            }
            .padding(18)
            .card()
        }
    }
}

/// Changement de foyer et accès aux réglages du foyer.
struct HouseholdMenu: View {
    @Environment(HomeStore.self) private var store
    @Environment(AppRouter.self) private var router

    var body: some View {
        Menu {
            if store.households.count > 1 {
                Section("Foyers") {
                    ForEach(store.households) { household in
                        Button {
                            store.switchHousehold(to: household.id)
                        } label: {
                            if household.id == store.activeHouseholdID {
                                Label(household.name, systemImage: "checkmark")
                            } else {
                                Text(household.name)
                            }
                        }
                    }
                }
            }
            Button("Réglages du foyer", systemImage: "gearshape") { router.selectedTab = .settings }
        } label: {
            Label("Foyer", systemImage: "house")
        }
    }
}

/// Routes du mode famille.
enum FamilyRoute: Hashable {
    case whoDoesWhat
    case members
    case assignments
    case member(UUID)
}
