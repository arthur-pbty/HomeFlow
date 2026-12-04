import Foundation
import HomeFlowCore
import Observation
import UserNotifications

/// Programme les rappels locaux à partir de l'instantané du foyer.
///
/// Aucun serveur : tout passe par `UNUserNotificationCenter`. Le plan est
/// recalculé à chaque modification, au retour au premier plan et lors des
/// rafraîchissements en arrière-plan, en restant sous la limite d'iOS
/// (64 notifications en attente).
@MainActor
@Observable
final class NotificationManager {
    enum Authorization: Equatable {
        case notDetermined
        case denied
        case authorized
    }

    enum Category {
        static let task = "HF_TASK"
        static let summary = "HF_SUMMARY"
        static let overdue = "HF_OVERDUE"
    }

    enum Action {
        static let clean = "HF_CLEAN"
        static let snoozeTomorrow = "HF_SNOOZE_TOMORROW"
        static let open = "HF_OPEN"
    }

    nonisolated static let taskIDKey = "taskID"
    nonisolated static let householdIDKey = "householdID"

    private(set) var authorization: Authorization = .notDetermined
    /// Vrai si toutes les échéances n'ont pas pu être programmées (limite iOS).
    private(set) var isPlanTruncated = false
    private(set) var scheduledCount = 0

    private var center: UNUserNotificationCenter { UNUserNotificationCenter.current() }

    static func registerCategories() {
        let clean = UNNotificationAction(identifier: Action.clean, title: "Nettoyé", options: [], icon: UNNotificationActionIcon(systemImageName: "checkmark.circle"))
        let snooze = UNNotificationAction(identifier: Action.snoozeTomorrow, title: "Reporter à demain", options: [], icon: UNNotificationActionIcon(systemImageName: "sunrise"))
        let open = UNNotificationAction(identifier: Action.open, title: "Ouvrir la tâche", options: [.foreground], icon: UNNotificationActionIcon(systemImageName: "arrow.up.forward.app"))
        let task = UNNotificationCategory(identifier: Category.task, actions: [clean, snooze, open], intentIdentifiers: [], options: [])
        let summary = UNNotificationCategory(identifier: Category.summary, actions: [], intentIdentifiers: [], options: [])
        let overdue = UNNotificationCategory(identifier: Category.overdue, actions: [], intentIdentifiers: [], options: [])
        UNUserNotificationCenter.current().setNotificationCategories([task, summary, overdue])
    }

    private func authorizationStatus() async -> UNAuthorizationStatus {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().getNotificationSettings { settings in
                continuation.resume(returning: settings.authorizationStatus)
            }
        }
    }

    private func pendingIdentifiers() async -> [String] {
        await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().getPendingNotificationRequests { requests in
                continuation.resume(returning: requests.map(\.identifier))
            }
        }
    }

    func refreshAuthorization() async {
        let status = await authorizationStatus()
        switch status {
        case .authorized, .provisional, .ephemeral: authorization = .authorized
        case .denied: authorization = .denied
        case .notDetermined: authorization = .notDetermined
        @unknown default: authorization = .denied
        }
    }

    /// Demande l'autorisation (après explication à l'utilisateur).
    @discardableResult
    func requestAuthorization() async -> Bool {
        let granted = await withCheckedContinuation { continuation in
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
                continuation.resume(returning: granted)
            }
        }
        await refreshAuthorization()
        return granted
    }

    /// Recalcule et applique le plan de notifications.
    func reschedule(snapshot: HomeSnapshot?, preferences: DevicePreferences, calendar: Calendar = .current) async {
        await refreshAuthorization()
        let pendingIDs = Set(await pendingIdentifiers())

        guard authorization == .authorized, let snapshot else {
            // Refus ou aucun foyer : on retire les rappels devenus inutiles.
            let managed = NotificationPlanner.diff(desired: [], pendingIdentifiers: pendingIDs).toRemove
            center.removePendingNotificationRequests(withIdentifiers: managed)
            scheduledCount = 0
            isPlanTruncated = false
            return
        }

        let candidates = snapshot.orderedItems.map { item in
            NotificationCandidate(
                taskID: item.id,
                taskName: item.name,
                kind: item.definition.kind,
                roomName: item.roomName,
                effectiveDueDate: item.dueDate,
                isActive: item.definition.isActive,
                notificationsEnabled: item.definition.notificationsEnabled && item.roomNotificationsEnabled,
                responsibility: item.evaluation.responsibility,
                responsibleName: item.responsibleName
            )
        }
        let prefs = NotificationPreferences(
            taskRemindersEnabled: preferences.taskRemindersEnabled,
            dailySummaryEnabled: preferences.dailySummaryEnabled,
            dailySummaryTime: preferences.dailySummaryTime,
            overdueRemindersEnabled: preferences.overdueRemindersEnabled,
            overdueReminderTime: preferences.overdueReminderTime,
            isFamilyMode: snapshot.isFamily,
            deviceMemberID: snapshot.deviceMemberID,
            deviceMemberName: snapshot.deviceMember?.name,
            includeSharedTasks: preferences.includeSharedTasks
        )
        let plan = NotificationPlanner(calendar: calendar).plan(candidates: candidates, preferences: prefs, now: Date())
        let diff = NotificationPlanner.diff(desired: plan.notifications, pendingIdentifiers: pendingIDs)
        center.removePendingNotificationRequests(withIdentifiers: diff.toRemove)

        for notification in diff.toAdd {
            let content = UNMutableNotificationContent()
            content.title = notification.title
            content.subtitle = notification.subtitle
            content.body = notification.body
            content.sound = .default
            content.threadIdentifier = notification.threadID
            var info: [String: String] = [Self.householdIDKey: snapshot.household.id.uuidString]
            switch notification.kind {
            case .task:
                content.categoryIdentifier = Category.task
                if let id = notification.taskID { info[Self.taskIDKey] = id.uuidString }
            case .dailySummary:
                content.categoryIdentifier = Category.summary
            case .overdueDigest:
                content.categoryIdentifier = Category.overdue
            }
            content.userInfo = info

            let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: notification.fireDate)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            // Même identifiant = remplacement : aucun doublon possible.
            let request = UNNotificationRequest(identifier: notification.id, content: content, trigger: trigger)
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                UNUserNotificationCenter.current().add(request) { _ in continuation.resume() }
            }
        }
        scheduledCount = plan.notifications.count
        isPlanTruncated = plan.isTruncated
    }
}
