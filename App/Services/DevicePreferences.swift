import Foundation
import HomeFlowCore
import Observation

/// Préférences propres à cet appareil (jamais synchronisées) : membre
/// associé, réglages de notification, foyer actif.
@MainActor
@Observable
final class DevicePreferences {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let raw = defaults.string(forKey: Keys.deviceID) {
            deviceID = raw
        } else {
            let id = UUID().uuidString
            defaults.set(id, forKey: Keys.deviceID)
            deviceID = id
        }
        activeHouseholdID = defaults.string(forKey: Keys.activeHousehold).flatMap(UUID.init(uuidString:))
        taskRemindersEnabled = defaults.object(forKey: Keys.taskReminders) as? Bool ?? true
        dailySummaryEnabled = defaults.object(forKey: Keys.dailySummary) as? Bool ?? true
        overdueRemindersEnabled = defaults.object(forKey: Keys.overdue) as? Bool ?? true
        includeSharedTasks = defaults.object(forKey: Keys.includeShared) as? Bool ?? true
        dailySummaryTime = Self.time(defaults, Keys.summaryTime) ?? .defaultSummaryTime
        overdueReminderTime = Self.time(defaults, Keys.overdueTime) ?? .defaultOverdueTime
        hasSeenNotificationPrimer = defaults.bool(forKey: Keys.notificationPrimer)
        userFirstName = defaults.string(forKey: Keys.firstName) ?? ""
        let rawMembers = defaults.dictionary(forKey: Keys.deviceMembers) as? [String: String] ?? [:]
        deviceMembers = rawMembers.reduce(into: [:]) { result, pair in
            if let household = UUID(uuidString: pair.key), let member = UUID(uuidString: pair.value) {
                result[household] = member
            }
        }
    }

    /// Identifiant anonyme et stable de l'appareil (départage des conflits).
    let deviceID: String

    var activeHouseholdID: UUID? {
        didSet { defaults.set(activeHouseholdID?.uuidString, forKey: Keys.activeHousehold) }
    }

    var taskRemindersEnabled: Bool {
        didSet { defaults.set(taskRemindersEnabled, forKey: Keys.taskReminders) }
    }

    var dailySummaryEnabled: Bool {
        didSet { defaults.set(dailySummaryEnabled, forKey: Keys.dailySummary) }
    }

    var overdueRemindersEnabled: Bool {
        didSet { defaults.set(overdueRemindersEnabled, forKey: Keys.overdue) }
    }

    var includeSharedTasks: Bool {
        didSet { defaults.set(includeSharedTasks, forKey: Keys.includeShared) }
    }

    var dailySummaryTime: ReminderTime {
        didSet { Self.store(dailySummaryTime, defaults, Keys.summaryTime) }
    }

    var overdueReminderTime: ReminderTime {
        didSet { Self.store(overdueReminderTime, defaults, Keys.overdueTime) }
    }

    var hasSeenNotificationPrimer: Bool {
        didSet { defaults.set(hasSeenNotificationPrimer, forKey: Keys.notificationPrimer) }
    }

    /// Prénom utilisé dans l'en-tête en mode individuel.
    var userFirstName: String {
        didSet { defaults.set(userFirstName, forKey: Keys.firstName) }
    }

    /// Profil familial associé à cet appareil, par foyer.
    private(set) var deviceMembers: [UUID: UUID] {
        didSet {
            let raw = Dictionary(uniqueKeysWithValues: deviceMembers.map { ($0.key.uuidString, $0.value.uuidString) })
            defaults.set(raw, forKey: Keys.deviceMembers)
        }
    }

    func deviceMember(for household: UUID) -> UUID? {
        deviceMembers[household]
    }

    func setDeviceMember(_ member: UUID?, for household: UUID) {
        deviceMembers[household] = member
    }

    private enum Keys {
        static let deviceID = "device.id"
        static let activeHousehold = "household.active"
        static let taskReminders = "notifications.tasks"
        static let dailySummary = "notifications.summary"
        static let overdue = "notifications.overdue"
        static let includeShared = "notifications.includeShared"
        static let summaryTime = "notifications.summaryTime"
        static let overdueTime = "notifications.overdueTime"
        static let notificationPrimer = "notifications.primerSeen"
        static let firstName = "user.firstName"
        static let deviceMembers = "family.deviceMembers"
    }

    private static func time(_ defaults: UserDefaults, _ key: String) -> ReminderTime? {
        guard let minutes = defaults.object(forKey: key) as? Int else { return nil }
        return ReminderTime(hour: minutes / 60, minute: minutes % 60)
    }

    private static func store(_ time: ReminderTime, _ defaults: UserDefaults, _ key: String) {
        defaults.set(time.minutesSinceMidnight, forKey: key)
    }
}
