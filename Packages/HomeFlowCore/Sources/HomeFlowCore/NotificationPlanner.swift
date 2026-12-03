import Foundation

/// Notification locale à programmer.
public struct PlannedNotification: Hashable, Sendable, Identifiable {
    public enum Kind: String, Sendable, Hashable {
        case task
        case overdueDigest
        case dailySummary
    }

    /// Identifiant stable : `task.<uuid>`, `overdue.<aaaa-mm-jj>`, `summary.<aaaa-mm-jj>`.
    public var id: String
    public var kind: Kind
    public var fireDate: Date
    public var title: String
    public var subtitle: String
    public var body: String
    public var taskID: UUID?
    public var threadID: String

    public init(id: String, kind: Kind, fireDate: Date, title: String, subtitle: String = "", body: String, taskID: UUID? = nil, threadID: String) {
        self.id = id
        self.kind = kind
        self.fireDate = fireDate
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.taskID = taskID
        self.threadID = threadID
    }
}

/// Élément vu par le planificateur.
public struct NotificationCandidate: Hashable, Sendable {
    public var taskID: UUID
    public var taskName: String
    public var kind: ItemKind
    public var roomName: String
    public var effectiveDueDate: Date?
    public var isActive: Bool
    /// Notifications activées pour l'élément **et** pour sa pièce.
    public var notificationsEnabled: Bool
    public var responsibility: Responsibility
    public var responsibleName: String?

    public init(
        taskID: UUID, taskName: String, kind: ItemKind = .object, roomName: String, effectiveDueDate: Date?,
        isActive: Bool = true, notificationsEnabled: Bool = true,
        responsibility: Responsibility = .everyone, responsibleName: String? = nil
    ) {
        self.taskID = taskID
        self.taskName = taskName
        self.kind = kind
        self.roomName = roomName
        self.effectiveDueDate = effectiveDueDate
        self.isActive = isActive
        self.notificationsEnabled = notificationsEnabled
        self.responsibility = responsibility
        self.responsibleName = responsibleName
    }
}

/// Préférences de notification de l'appareil.
public struct NotificationPreferences: Hashable, Sendable {
    public var taskRemindersEnabled: Bool
    public var dailySummaryEnabled: Bool
    public var dailySummaryTime: ReminderTime
    public var overdueRemindersEnabled: Bool
    public var overdueReminderTime: ReminderTime
    public var isFamilyMode: Bool
    /// Membre associé à cet appareil (mode famille).
    public var deviceMemberID: UUID?
    public var deviceMemberName: String?
    /// En mode famille, notifier aussi les tâches communes (« Tout le monde ») et sans responsable.
    public var includeSharedTasks: Bool

    public init(
        taskRemindersEnabled: Bool = true,
        dailySummaryEnabled: Bool = true,
        dailySummaryTime: ReminderTime = .defaultSummaryTime,
        overdueRemindersEnabled: Bool = true,
        overdueReminderTime: ReminderTime = .defaultOverdueTime,
        isFamilyMode: Bool = false,
        deviceMemberID: UUID? = nil,
        deviceMemberName: String? = nil,
        includeSharedTasks: Bool = true
    ) {
        self.taskRemindersEnabled = taskRemindersEnabled
        self.dailySummaryEnabled = dailySummaryEnabled
        self.dailySummaryTime = dailySummaryTime
        self.overdueRemindersEnabled = overdueRemindersEnabled
        self.overdueReminderTime = overdueReminderTime
        self.isFamilyMode = isFamilyMode
        self.deviceMemberID = deviceMemberID
        self.deviceMemberName = deviceMemberName
        self.includeSharedTasks = includeSharedTasks
    }
}

/// Planifie les notifications locales en respectant la limite d'iOS
/// (64 notifications en attente par application). Le plan est recalculé
/// à chaque modification et à chaque retour au premier plan : seules les
/// échéances les plus proches sont programmées.
public struct NotificationPlanner: Sendable {
    /// Limite système d'iOS.
    public static let systemLimit = 64
    /// Marge conservée sous la limite système.
    public static let defaultBudget = 60
    public static let summaryDays = 7
    public static let overdueDigestDays = 3

    public var calendar: Calendar
    public var budget: Int

    public init(calendar: Calendar = .current, budget: Int = NotificationPlanner.defaultBudget) {
        self.calendar = calendar
        self.budget = min(budget, Self.systemLimit)
    }

    public struct Plan: Sendable {
        public var notifications: [PlannedNotification]
        /// Vrai si des rappels d'éléments n'ont pas pu être programmés faute de place.
        public var isTruncated: Bool
    }

    /// Indique si un élément concerne l'utilisateur de cet appareil.
    public static func isRelevant(_ candidate: NotificationCandidate, preferences: NotificationPreferences) -> Bool {
        guard candidate.isActive, candidate.notificationsEnabled else { return false }
        guard preferences.isFamilyMode, let me = preferences.deviceMemberID else { return true }
        switch candidate.responsibility {
        case .member(let id): return id == me
        case .everyone, .unassigned: return preferences.includeSharedTasks
        }
    }

    public func plan(candidates: [NotificationCandidate], preferences: NotificationPreferences, now: Date) -> Plan {
        let relevant = candidates.filter { Self.isRelevant($0, preferences: preferences) }
        var fixed: [PlannedNotification] = []

        if preferences.dailySummaryEnabled {
            fixed += dailySummaries(relevant, preferences: preferences, now: now)
        }
        if preferences.overdueRemindersEnabled {
            fixed += overdueDigests(relevant, preferences: preferences, now: now)
        }

        var taskNotifications: [PlannedNotification] = []
        if preferences.taskRemindersEnabled {
            taskNotifications = relevant.compactMap { candidate in
                guard let due = candidate.effectiveDueDate, due > now else { return nil }
                return taskNotification(candidate, fireDate: due, preferences: preferences)
            }
            .sorted { ($0.fireDate, $0.id) < ($1.fireDate, $1.id) }
        }

        let available = max(budget - fixed.count, 0)
        let truncated = taskNotifications.count > available
        let kept = Array(taskNotifications.prefix(available))
        let all = (fixed + kept).sorted { ($0.fireDate, $0.id) < ($1.fireDate, $1.id) }
        return Plan(notifications: all, isTruncated: truncated)
    }

    // MARK: - Contenus

    func taskNotification(_ candidate: NotificationCandidate, fireDate: Date, preferences: NotificationPreferences) -> PlannedNotification {
        let body: String
        if preferences.isFamilyMode, case .member = candidate.responsibility, let name = candidate.responsibleName {
            body = "\(name), c'est à ton tour : « \(candidate.taskName) »."
        } else {
            switch candidate.kind {
            case .object: body = "Il est temps de nettoyer « \(candidate.taskName) »."
            case .task: body = "C'est le moment : « \(candidate.taskName) »."
            }
        }
        return PlannedNotification(
            id: Self.taskIdentifier(candidate.taskID),
            kind: .task,
            fireDate: fireDate,
            title: candidate.taskName,
            subtitle: candidate.roomName,
            body: body,
            taskID: candidate.taskID,
            threadID: "room.\(candidate.roomName)"
        )
    }

    func dailySummaries(_ tasks: [NotificationCandidate], preferences: NotificationPreferences, now: Date) -> [PlannedNotification] {
        var result: [PlannedNotification] = []
        let today = calendar.startOfDay(for: now)
        for offset in 0..<Self.summaryDays {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            let fire = preferences.dailySummaryTime.applied(to: day, calendar: calendar)
            guard fire > now, let nextDay = calendar.date(byAdding: .day, value: 1, to: day) else { continue }
            // Tout ce qui sera dû d'ici la fin de la journée, retards compris.
            let due = tasks.filter { ($0.effectiveDueDate ?? .distantFuture) < nextDay }
            guard !due.isEmpty else { continue }
            let rooms = Set(due.map(\.roomName)).count
            let taskWord = due.count > 1 ? "tâches sont prévues" : "tâche est prévue"
            let roomWord = rooms > 1 ? "\(rooms) pièces" : "1 pièce"
            var body = "Aujourd'hui, \(due.count) \(taskWord) dans \(roomWord)."
            let names = due.sorted { ($0.effectiveDueDate ?? .distantFuture) < ($1.effectiveDueDate ?? .distantFuture) }
                .prefix(3).map(\.taskName)
            body += " " + names.joined(separator: ", ") + (due.count > 3 ? "…" : ".")
            let title: String
            if preferences.isFamilyMode, let name = preferences.deviceMemberName {
                title = "\(name), ta journée"
            } else {
                title = "Programme du jour"
            }
            result.append(PlannedNotification(
                id: "summary.\(Self.dayKey(day, calendar: calendar))",
                kind: .dailySummary,
                fireDate: fire,
                title: title,
                body: body,
                threadID: "summary"
            ))
        }
        return result
    }

    func overdueDigests(_ tasks: [NotificationCandidate], preferences: NotificationPreferences, now: Date) -> [PlannedNotification] {
        var result: [PlannedNotification] = []
        let today = calendar.startOfDay(for: now)
        for offset in 0..<Self.overdueDigestDays {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
            let fire = preferences.overdueReminderTime.applied(to: day, calendar: calendar)
            guard fire > now else { continue }
            // En retard à ce moment-là : échéance un jour antérieur.
            let late = tasks.filter { candidate in
                guard let due = candidate.effectiveDueDate else { return false }
                return calendar.startOfDay(for: due) < day
            }
            guard !late.isEmpty else { continue }
            let names = late.prefix(3).map(\.taskName).joined(separator: ", ")
            let body = late.count == 1
                ? "« \(names) » attend toujours. Un petit moment aujourd'hui ?"
                : "\(late.count) tâches attendent : \(names)\(late.count > 3 ? "…" : ".")"
            result.append(PlannedNotification(
                id: "overdue.\(Self.dayKey(day, calendar: calendar))",
                kind: .overdueDigest,
                fireDate: fire,
                title: late.count == 1 ? "Une tâche en retard" : "Tâches en retard",
                body: body,
                threadID: "overdue"
            ))
        }
        return result
    }

    // MARK: - Identifiants

    public static let taskPrefix = "task."

    public static func taskIdentifier(_ id: UUID) -> String { taskPrefix + id.uuidString }

    public static func taskID(fromIdentifier identifier: String) -> UUID? {
        guard identifier.hasPrefix(taskPrefix) else { return nil }
        return UUID(uuidString: String(identifier.dropFirst(taskPrefix.count)))
    }

    static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Différence entre le plan voulu et les notifications en attente.
    public static func diff(desired: [PlannedNotification], pendingIdentifiers: Set<String>, managedPrefixes: [String] = ["task.", "overdue.", "summary."])
        -> (toRemove: [String], toAdd: [PlannedNotification]) {
        let desiredIDs = Set(desired.map(\.id))
        let toRemove = pendingIdentifiers.filter { id in
            managedPrefixes.contains { id.hasPrefix($0) } && !desiredIDs.contains(id)
        }
        return (toRemove.sorted(), desired)
    }
}
