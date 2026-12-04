import Foundation
import HomeFlowCore
import Observation
import SwiftData
import SwiftUI

/// Navigation transverse (liens profonds, notifications, annulation).
@MainActor
@Observable
final class AppRouter {
    enum Tab: Hashable {
        case home, rooms, history, settings
    }

    var selectedTab: Tab = .home
    /// Élément à ouvrir (depuis une notification ou un widget).
    var itemToOpen: UUID?
    /// Dernier nettoyage enregistré, pour proposer « Annuler ».
    var undoCandidate: UndoCandidate?

    struct UndoCandidate: Identifiable, Equatable {
        let id: UUID
        let logID: UUID
        let message: String
    }

    func open(item: UUID) {
        selectedTab = .home
        itemToOpen = item
    }

    func handle(url: URL) {
        guard url.scheme == "homeflow" else { return }
        if url.host() == "item", let id = UUID(uuidString: url.lastPathComponent) {
            open(item: id)
        } else if url.host() == "today" {
            selectedTab = .home
        }
    }
}

/// Racine de composition : crée et relie tous les services une seule fois.
@MainActor
@Observable
final class AppServices {
    static let shared = AppServices()

    let container: ModelContainer
    let preferences: DevicePreferences
    let store: HomeStore
    let notifications: NotificationManager
    let sync: CloudSyncService
    let router: AppRouter

    private var rescheduleTask: Task<Void, Never>?

    private init() {
        let loaded = PersistenceController.load()
        container = loaded.container
        preferences = DevicePreferences()
        store = HomeStore(context: loaded.container.mainContext, preferences: preferences, isUsingFallbackStore: loaded.persistentStoreError != nil)
        notifications = NotificationManager()
        sync = CloudSyncService(store: store)
        router = AppRouter()

        store.onSnapshotChanged = { [weak self] snapshot in
            self?.snapshotDidChange(snapshot)
        }
        store.onRecordsChanged = { [weak self] saved, deleted in
            self?.sync.recordsChanged(saved: saved, deleted: deleted)
        }
        snapshotDidChange(store.snapshot)

        // Changement de jour (minuit, fuseau horaire, heure système) :
        // les statuts « aujourd'hui / en retard » doivent être recalculés.
        for name in [Notification.Name.NSCalendarDayChanged, .NSSystemTimeZoneDidChange, .NSSystemClockDidChange] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                Task { @MainActor in AppServices.shared.store.reload() }
            }
        }
    }

    /// Après chaque changement : widget et notifications (regroupés).
    private func snapshotDidChange(_ snapshot: HomeSnapshot?) {
        // En stockage de secours, on n'écrase pas les rappels et le widget
        // existants avec un état vide.
        guard !store.isUsingFallbackStore else { return }
        WidgetSnapshotWriter.write(snapshot)
        rescheduleTask?.cancel()
        rescheduleTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self else { return }
            await self.notifications.reschedule(snapshot: self.store.snapshot, preferences: self.preferences)
        }
    }

    /// Reprogramme immédiatement (changement de préférences).
    func rescheduleNotifications() async {
        await notifications.reschedule(snapshot: store.snapshot, preferences: preferences)
    }

    /// Retour au premier plan : nouvelle journée, nouveaux statuts, synchro.
    func becameActive() async {
        store.reload()
        await notifications.refreshAuthorization()
        await sync.start()
        await sync.syncNow()
    }

    // MARK: - Actions des notifications

    func handleNotificationAction(_ action: String, itemID: UUID, householdID: UUID?) async {
        if let householdID, householdID != store.activeHouseholdID,
           store.households.contains(where: { $0.id == householdID }) {
            store.switchHousehold(to: householdID)
        }
        switch action {
        case NotificationManager.Action.clean:
            store.markCleaned(itemID)
        case NotificationManager.Action.snoozeTomorrow:
            store.snooze(itemID, option: .tomorrow)
        default:
            router.open(item: itemID)
        }
        await rescheduleNotifications()
        await sync.syncNow()
    }

    // MARK: - Arrière-plan

    /// Rafraîchissement périodique : la journée change, le plan de
    /// notifications glisse (limite de 64 rappels).
    func backgroundRefresh() async {
        store.reload()
        await sync.start()
        await sync.syncNow()
        await rescheduleNotifications()
    }
}
