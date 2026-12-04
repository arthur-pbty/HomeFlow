import CloudKit
import HomeFlowCore
import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(HomeStore.self) private var store
    @Environment(DevicePreferences.self) private var preferences
    @Environment(NotificationManager.self) private var notifications
    @Environment(CloudSyncService.self) private var sync

    @State private var householdName = ""
    @State private var showDeviceMember = false
    @State private var showNewHousehold = false
    @State private var confirmDelete = false
    @State private var confirmSolo = false
    @State private var exportURL: URL?

    var body: some View {
        NavigationStack {
            if let snapshot = store.snapshot {
                Form {
                    householdSection(snapshot)
                    if snapshot.isFamily { familySection(snapshot) }
                    NotificationSettingsSection()
                    SyncSettingsSection(snapshot: snapshot)
                    dataSection(snapshot)
                    aboutSection
                }
                .navigationTitle("Réglages")
                .navigationDestination(for: FamilyRoute.self) { route in
                    switch route {
                    case .members: MembersView()
                    case .assignments: AssignmentBoardView()
                    case .whoDoesWhat: WhoDoesWhatView()
                    case .member(let id): MemberDetailView(memberID: id)
                    }
                }
                .navigationDestination(for: ItemRoute.self) { ItemDetailView(itemID: $0.id) }
                .sheet(isPresented: $showDeviceMember) { DeviceMemberPicker() }
                .sheet(isPresented: $showNewHousehold) { OnboardingView(isAdditionalHousehold: true) }
                .onAppear { householdName = snapshot.household.name }
                .onChange(of: snapshot.household.id) { householdName = store.snapshot?.household.name ?? "" }
            }
        }
    }

    // MARK: - Foyer

    private func householdSection(_ snapshot: HomeSnapshot) -> some View {
        Section {
            TextField("Nom du foyer", text: $householdName)
                .onSubmit { store.updateHousehold(name: householdName) }
                .disabled(!snapshot.canManage)
            Picker("Mode", selection: Binding(
                get: { snapshot.household.mode },
                set: { mode in
                    if mode == .solo { confirmSolo = true } else { switchToFamily(snapshot) }
                }
            )) {
                ForEach(HouseholdMode.allCases) { Text($0.label).tag($0) }
            }
            .disabled(!snapshot.canManage)
            .confirmationDialog("Repasser en mode individuel ?", isPresented: $confirmSolo, titleVisibility: .visible) {
                Button("Mode individuel") { store.updateHousehold(mode: .solo) }
            } message: {
                Text("Les membres et leurs attributions sont conservés et réapparaîtront si vous revenez en mode famille.")
            }
            if preferences.userFirstName.isEmpty || !snapshot.isFamily {
                TextField("Votre prénom (accueil)", text: Binding(get: { preferences.userFirstName }, set: { preferences.userFirstName = $0 }))
                    .textContentType(.givenName)
            }
            DatePicker("Heure de rappel par défaut", selection: Binding(
                get: { snapshot.household.defaultReminderTime.asDate },
                set: { store.updateHousehold(defaultReminderTime: ReminderTime(date: $0)) }
            ), displayedComponents: .hourAndMinute)
        } header: {
            Text("Foyer")
        } footer: {
            if !snapshot.canManage { Text("Seul un administrateur peut modifier le foyer.") }
        }
    }

    private func switchToFamily(_ snapshot: HomeSnapshot) {
        store.updateHousehold(mode: .family)
        if snapshot.members.isEmpty {
            let name = preferences.userFirstName.isEmpty ? "Moi" : preferences.userFirstName
            if let id = store.addMember(name: name, color: .ocean, avatarSymbol: nil, role: .admin) {
                store.setDeviceMember(id)
            }
        }
    }

    private func familySection(_ snapshot: HomeSnapshot) -> some View {
        Section("Famille") {
            NavigationLink(value: FamilyRoute.members) {
                LabeledContent("Membres", value: "\(snapshot.activeMembers.count)")
            }
            NavigationLink("Répartition des tâches", value: FamilyRoute.assignments)
            NavigationLink("Qui doit faire quoi ?", value: FamilyRoute.whoDoesWhat)
            Button { showDeviceMember = true } label: {
                LabeledContent("Mon profil sur cet iPhone") {
                    Text(snapshot.deviceMember?.name ?? "À choisir").foregroundStyle(snapshot.deviceMember == nil ? .orange : .secondary)
                }
            }
            .foregroundStyle(.primary)
        }
    }

    // MARK: - Données

    private func dataSection(_ snapshot: HomeSnapshot) -> some View {
        Section {
            if store.households.count > 1 {
                Picker("Foyer affiché", selection: Binding(get: { snapshot.household.id }, set: { store.switchHousehold(to: $0) })) {
                    ForEach(store.households) { Text($0.name).tag($0.id) }
                }
            }
            Button("Créer un autre foyer", systemImage: "plus") { showNewHousehold = true }
            if let exportURL {
                ShareLink(item: exportURL) { Label("Partager l'export (JSON)", systemImage: "square.and.arrow.up") }
            } else {
                Button("Exporter mes données", systemImage: "square.and.arrow.up") { export() }
            }
            Button(snapshot.household.syncScope == .sharedCloud ? "Quitter ce foyer" : "Supprimer ce foyer", systemImage: "trash", role: .destructive) {
                confirmDelete = true
            }
            .confirmationDialog(snapshot.household.syncScope == .sharedCloud ? "Quitter « \(snapshot.household.name) » ?" : "Supprimer « \(snapshot.household.name) » ?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button(snapshot.household.syncScope == .sharedCloud ? "Quitter" : "Supprimer définitivement", role: .destructive) {
                    store.deleteHousehold(snapshot.household.id)
                }
            } message: {
                Text(snapshot.household.syncScope == .privateCloud
                     ? "Pièces, éléments, membres et historique seront supprimés de cet iPhone et d'iCloud, y compris pour les membres invités."
                     : "Pièces, éléments, membres et historique seront supprimés de cet iPhone.")
            }
        } header: {
            Text("Données")
        } footer: {
            Text("L'export contient l'organisation du foyer et tout l'historique, dans un fichier lisible.")
        }
    }

    private func export() {
        do {
            let data = try store.exportData()
            let name = "HomeFlow-\(Date().formatted(.iso8601.year().month().day())).json"
            let url = URL.temporaryDirectory.appending(path: name)
            try data.write(to: url, options: .atomic)
            exportURL = url
        } catch {
            store.lastError = UserFacingError(title: "Export impossible", message: error.localizedDescription)
        }
    }

    private var aboutSection: some View {
        Section {
            LabeledContent("Version", value: AppConfiguration.version)
            Label("Aucune publicité, aucun suivi, aucun compte à créer. Vos données restent sur vos appareils et, si vous l'activez, dans votre iCloud.", systemImage: "hand.raised")
                .font(.footnote)
                .foregroundStyle(.secondary)
        } header: {
            Text("À propos")
        }
    }
}

/// Réglages des notifications de cet appareil.
struct NotificationSettingsSection: View {
    @Environment(DevicePreferences.self) private var preferences
    @Environment(NotificationManager.self) private var notifications
    @Environment(HomeStore.self) private var store
    @Environment(\.openURL) private var openURL

    var body: some View {
        @Bindable var prefs = preferences
        Section {
            switch notifications.authorization {
            case .authorized:
                Toggle("Rappels des éléments", isOn: $prefs.taskRemindersEnabled)
                Toggle("Résumé quotidien", isOn: $prefs.dailySummaryEnabled)
                if prefs.dailySummaryEnabled {
                    DatePicker("Heure du résumé", selection: Binding(get: { prefs.dailySummaryTime.asDate }, set: { prefs.dailySummaryTime = ReminderTime(date: $0) }), displayedComponents: .hourAndMinute)
                }
                Toggle("Rappel des retards", isOn: $prefs.overdueRemindersEnabled)
                if prefs.overdueRemindersEnabled {
                    DatePicker("Heure du rappel", selection: Binding(get: { prefs.overdueReminderTime.asDate }, set: { prefs.overdueReminderTime = ReminderTime(date: $0) }), displayedComponents: .hourAndMinute)
                }
                if store.snapshot?.isFamily == true {
                    Toggle("Tâches communes aussi", isOn: $prefs.includeSharedTasks)
                }
            case .notDetermined:
                Button("Activer les rappels", systemImage: "bell.badge") {
                    Task {
                        await notifications.requestAuthorization()
                        preferences.hasSeenNotificationPrimer = true
                        await AppServices.shared.rescheduleNotifications()
                    }
                }
            case .denied:
                Label("Les notifications sont désactivées pour HomeFlow.", systemImage: "bell.slash")
                    .foregroundStyle(.secondary)
                Button("Ouvrir les Réglages d'iOS") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
            }
        } header: {
            Text("Notifications")
        } footer: {
            switch notifications.authorization {
            case .authorized:
                if notifications.isPlanTruncated {
                    Text("iOS limite le nombre de rappels programmés : les plus proches sont programmés en priorité, les suivants le seront automatiquement.")
                } else {
                    Text("\(notifications.scheduledCount) rappel\(notifications.scheduledCount > 1 ? "s" : "") programmé\(notifications.scheduledCount > 1 ? "s" : ""). Les rappels se règlent aussi par pièce et par élément.")
                }
            case .denied:
                Text("L'app reste entièrement utilisable : les échéances s'affichent dans l'accueil.")
            case .notDetermined:
                Text("Recevez un rappel quand un élément doit être nettoyé.")
            }
        }
        .onChange(of: preferences.taskRemindersEnabled) { reschedule() }
        .onChange(of: preferences.dailySummaryEnabled) { reschedule() }
        .onChange(of: preferences.overdueRemindersEnabled) { reschedule() }
        .onChange(of: preferences.includeSharedTasks) { reschedule() }
        .onChange(of: preferences.dailySummaryTime) { reschedule() }
        .onChange(of: preferences.overdueReminderTime) { reschedule() }
    }

    private func reschedule() {
        Task { await AppServices.shared.rescheduleNotifications() }
    }
}

/// iCloud : synchronisation et partage familial.
struct SyncSettingsSection: View {
    @Environment(CloudSyncService.self) private var sync
    @Environment(HomeStore.self) private var store
    var snapshot: HomeSnapshot

    @State private var share: ShareItem?
    @State private var isPreparing = false
    @State private var errorMessage: String?

    var body: some View {
        Section {
            switch sync.status {
            case .disabledInBuild:
                Label("Synchronisation non disponible dans cette version", systemImage: "icloud.slash")
            case .checking:
                Label("Vérification d'iCloud…", systemImage: "icloud")
            case .noAccount:
                Label("Connectez-vous à iCloud dans les Réglages d'iOS pour synchroniser.", systemImage: "person.crop.circle.badge.exclamationmark")
            case .restricted:
                Label("iCloud est restreint sur cet appareil.", systemImage: "lock.icloud")
            case .temporarilyUnavailable:
                Label("iCloud est temporairement indisponible.", systemImage: "exclamationmark.icloud")
            case .available:
                availableContent
            }
            if let message = errorMessage ?? sync.lastErrorMessage {
                Text(message).font(.footnote).foregroundStyle(.orange)
            }
        } header: {
            Text("iCloud et partage")
        } footer: {
            footer
        }
        .sheet(item: $share) { item in
            if let container = sync.cloudContainer {
                CloudSharingView(share: item.share, container: container)
                    .ignoresSafeArea()
            }
        }
    }

    @ViewBuilder private var availableContent: some View {
        switch snapshot.household.syncScope {
        case .local:
            Button("Synchroniser ce foyer avec iCloud", systemImage: "icloud.and.arrow.up") {
                Task { await sync.enableSync(for: snapshot.household.id) }
            }
        case .privateCloud, .sharedCloud:
            LabeledContent("Synchronisation") {
                if sync.isSyncing {
                    ProgressView()
                } else {
                    Text(sync.lastSyncDate.map { "à \(Formatters.time($0))" } ?? "Activée")
                }
            }
            Button("Synchroniser maintenant", systemImage: "arrow.triangle.2.circlepath") {
                Task { await sync.syncNow() }
            }
        }
        if snapshot.isFamily && snapshot.household.syncScope != .sharedCloud && snapshot.canManage {
            Button {
                Task { await prepareShare() }
            } label: {
                HStack {
                    Label("Inviter des membres", systemImage: "person.crop.circle.badge.plus")
                    if isPreparing { Spacer(); ProgressView() }
                }
            }
            .disabled(isPreparing)
        }
        if snapshot.household.syncScope == .sharedCloud {
            Label("Foyer partagé avec vous", systemImage: "person.2.circle")
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var footer: some View {
        switch sync.status {
        case .disabledInBuild:
            Text("Cette installation n'a pas la capacité iCloud (installation via SideStore ou build non signé). Tout fonctionne en local sur cet iPhone, y compris le mode famille. Le partage entre plusieurs iPhone nécessite une version signée avec un compte Apple Developer et la capacité CloudKit.")
        case .available:
            Text("Les membres invités rejoignent le foyer depuis le lien reçu (Messages, Mail…) avec leur identifiant Apple. Les données restent utilisables hors connexion et se synchronisent dès que le réseau revient.")
        default:
            Text("HomeFlow reste entièrement utilisable sans iCloud.")
        }
    }

    private func prepareShare() async {
        isPreparing = true
        defer { isPreparing = false }
        do {
            share = ShareItem(share: try await sync.share(for: snapshot.household.id))
            errorMessage = nil
        } catch {
            errorMessage = CloudSyncService.describe(error)
        }
    }
}

/// Enveloppe identifiable pour présenter un partage.
struct ShareItem: Identifiable {
    let share: CKShare
    var id: CKRecord.ID { share.recordID }
}

/// Feuille système de gestion des invitations iCloud.
struct CloudSharingView: UIViewControllerRepresentable {
    let share: CKShare
    let container: CKContainer

    func makeCoordinator() -> Coordinator { Coordinator(title: share[CKShare.SystemFieldKey.title] as? String ?? "HomeFlow") }

    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: share, container: container)
        controller.availablePermissions = [.allowPrivate, .allowReadWrite]
        controller.delegate = context.coordinator
        controller.modalPresentationStyle = .formSheet
        return controller
    }

    func updateUIViewController(_ controller: UICloudSharingController, context: Context) {}

    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        let title: String
        init(title: String) { self.title = title }

        func cloudSharingController(_ csc: UICloudSharingController, failedToSaveShareWithError error: any Error) {}

        func itemTitle(for csc: UICloudSharingController) -> String? { title }
    }
}
