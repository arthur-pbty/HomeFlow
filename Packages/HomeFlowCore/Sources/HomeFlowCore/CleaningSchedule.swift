import Foundation

/// Données nécessaires au calcul de l'échéance d'un élément.
///
/// L'état « dernier nettoyage / prochaine échéance » n'est jamais saisi
/// directement : il est **dérivé** de l'historique (`latestCleaningAt`) et
/// de la réponse donnée à la création (`initialLastCleanedAt` ou
/// `firstDueDate`). Ainsi, deux appareils qui reçoivent les mêmes
/// nettoyages calculent toujours la même échéance.
public struct ScheduleInput: Hashable, Sendable {
    public var frequency: Frequency
    public var reminderTime: ReminderTime
    /// Date déclarée à la création (« nettoyé hier », « le 3 décembre »…).
    public var initialLastCleanedAt: Date?
    /// Première échéance choisie directement à la création.
    public var firstDueDate: Date?
    /// Date du nettoyage le plus récent de l'historique.
    public var latestCleaningAt: Date?
    /// Report en cours (n'est jamais un nettoyage).
    public var snoozedUntil: Date?
    /// Moment où le report a été demandé : un report antérieur au dernier
    /// nettoyage est ignoré.
    public var snoozedAt: Date?
    public var isActive: Bool

    public init(
        frequency: Frequency,
        reminderTime: ReminderTime = .defaultTaskTime,
        initialLastCleanedAt: Date? = nil,
        firstDueDate: Date? = nil,
        latestCleaningAt: Date? = nil,
        snoozedUntil: Date? = nil,
        snoozedAt: Date? = nil,
        isActive: Bool = true
    ) {
        self.frequency = frequency
        self.reminderTime = reminderTime
        self.initialLastCleanedAt = initialLastCleanedAt
        self.firstDueDate = firstDueDate
        self.latestCleaningAt = latestCleaningAt
        self.snoozedUntil = snoozedUntil
        self.snoozedAt = snoozedAt
        self.isActive = isActive
    }
}

/// Résultat du calcul d'échéance.
public struct ScheduleState: Hashable, Sendable {
    /// Dernier nettoyage connu (historique ou déclaration initiale).
    public var lastCleanedAt: Date?
    /// Échéance « normale » du cycle, calculée depuis le dernier nettoyage.
    public var dueDate: Date?
    /// Échéance effective, en tenant compte d'un report éventuel.
    public var effectiveDueDate: Date?
    /// Report actif, s'il y en a un.
    public var activeSnooze: Date?
}

/// Moteur centralisé de calcul des échéances.
public struct CleaningScheduleEngine: Sendable {
    public var calendar: Calendar

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    /// Prochaine échéance après un nettoyage réel : le jour de
    /// `lastCleaned + fréquence`, à l'heure de rappel.
    ///
    /// Les mois et années sont ajoutés avec `Calendar`, jamais en jours :
    /// nettoyé le 31 janvier tous les mois → échéance le 28 (ou 29) février.
    public func nextDueDate(after lastCleaned: Date, frequency: Frequency, reminderTime: ReminderTime) -> Date {
        let startDay = calendar.startOfDay(for: lastCleaned)
        let target = calendar.date(byAdding: frequency.dateComponents, to: startDay) ?? startDay
        return reminderTime.applied(to: target, calendar: calendar)
    }

    public func state(for input: ScheduleInput) -> ScheduleState {
        let lastCleaned = Self.latest(input.latestCleaningAt, input.initialLastCleanedAt)

        let due: Date?
        if input.latestCleaningAt == nil, let firstDue = input.firstDueDate {
            due = firstDue
        } else if let lastCleaned {
            due = nextDueDate(after: lastCleaned, frequency: input.frequency, reminderTime: input.reminderTime)
        } else {
            due = nil
        }

        var snooze: Date?
        if let until = input.snoozedUntil {
            let snoozeIsCurrent: Bool
            if let cleaned = input.latestCleaningAt {
                snoozeIsCurrent = (input.snoozedAt ?? .distantPast) > cleaned
            } else {
                snoozeIsCurrent = true
            }
            if snoozeIsCurrent { snooze = until }
        }

        let effective: Date?
        switch (due, snooze) {
        case let (due?, snooze?): effective = max(due, snooze)
        case let (due?, nil): effective = due
        case let (nil, snooze?): effective = snooze
        case (nil, nil): effective = nil
        }
        // Un report n'est « actif » que s'il repousse réellement l'échéance.
        let activeSnooze: Date? = {
            guard let snooze else { return nil }
            if let due, snooze <= due { return nil }
            return snooze
        }()

        return ScheduleState(lastCleanedAt: lastCleaned, dueDate: due, effectiveDueDate: effective, activeSnooze: activeSnooze)
    }

    /// Statut affiché d'un élément à l'instant `now`.
    public func status(for input: ScheduleInput, now: Date) -> TaskStatus {
        status(for: state(for: input), isActive: input.isActive, now: now)
    }

    public func status(for state: ScheduleState, isActive: Bool, now: Date) -> TaskStatus {
        guard isActive else { return .disabled }
        guard let due = state.effectiveDueDate else { return .noDueDate }
        let today = calendar.startOfDay(for: now)
        let dueDay = calendar.startOfDay(for: due)
        if let snooze = state.activeSnooze, snooze > now {
            // Reporté : on n'affiche pas l'élément comme en retard.
            return .snoozed
        }
        if dueDay < today { return .overdue }
        if dueDay == today { return .dueToday }
        let soonLimit = calendar.date(byAdding: .day, value: Self.soonThresholdDays, to: today) ?? today
        if dueDay <= soonLimit { return .soon }
        return .upToDate
    }

    /// Nombre de jours de retard (0 si l'élément n'est pas en retard).
    public func overdueDays(for state: ScheduleState, now: Date) -> Int {
        guard let due = state.effectiveDueDate else { return 0 }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: due), to: calendar.startOfDay(for: now)).day ?? 0
        return max(days, 0)
    }

    /// Un élément est dit « bientôt à faire » s'il arrive dans les 2 jours.
    public static let soonThresholdDays = 2

    /// Indique si un nettoyage a eu lieu en retard par rapport à l'échéance du cycle.
    public func wasLate(cleanedAt: Date, dueAt: Date?) -> Bool {
        guard let dueAt else { return false }
        return calendar.startOfDay(for: cleanedAt) > calendar.startOfDay(for: dueAt)
    }

    // MARK: - Reports

    /// Date d'un report rapide.
    public func snoozeDate(for option: SnoozeOption, now: Date, reminderTime: ReminderTime) -> Date {
        switch option {
        case .oneHour:
            return now.addingTimeInterval(3_600)
        case .threeHours:
            return now.addingTimeInterval(3 * 3_600)
        case .tomorrow:
            let day = calendar.date(byAdding: .day, value: 1, to: now) ?? now
            return reminderTime.applied(to: day, calendar: calendar)
        case .inTwoDays:
            let day = calendar.date(byAdding: .day, value: 2, to: now) ?? now
            return reminderTime.applied(to: day, calendar: calendar)
        case .custom(let date):
            return date
        }
    }

    private static func latest(_ a: Date?, _ b: Date?) -> Date? {
        switch (a, b) {
        case let (a?, b?): max(a, b)
        case let (a?, nil): a
        case let (nil, b?): b
        case (nil, nil): nil
        }
    }
}

/// Statut d'entretien d'un élément.
public enum TaskStatus: String, Codable, Sendable, CaseIterable {
    case overdue
    case dueToday
    case soon
    case snoozed
    case upToDate
    case noDueDate
    case disabled

    /// Ordre de priorité d'affichage (le plus urgent d'abord).
    public var urgencyRank: Int {
        switch self {
        case .overdue: 0
        case .dueToday: 1
        case .soon: 2
        case .snoozed: 3
        case .upToDate: 4
        case .noDueDate: 5
        case .disabled: 6
        }
    }

    public var label: String {
        switch self {
        case .overdue: "En retard"
        case .dueToday: "Aujourd'hui"
        case .soon: "Bientôt"
        case .snoozed: "Reporté"
        case .upToDate: "À jour"
        case .noDueDate: "Sans échéance"
        case .disabled: "Désactivé"
        }
    }

    /// Doit être fait aujourd'hui (en retard compris).
    public var needsAction: Bool { self == .overdue || self == .dueToday }
}

/// Reports rapides proposés à l'utilisateur.
public enum SnoozeOption: Hashable, Sendable {
    case oneHour
    case threeHours
    case tomorrow
    case inTwoDays
    case custom(Date)

    public static let quickOptions: [SnoozeOption] = [.oneHour, .threeHours, .tomorrow, .inTwoDays]

    public var label: String {
        switch self {
        case .oneHour: "Dans 1 heure"
        case .threeHours: "Dans 3 heures"
        case .tomorrow: "Demain"
        case .inTwoDays: "Dans 2 jours"
        case .custom: "Choisir une date"
        }
    }

    public var systemImage: String {
        switch self {
        case .oneHour: "clock"
        case .threeHours: "clock.badge"
        case .tomorrow: "sunrise"
        case .inTwoDays: "calendar"
        case .custom: "calendar.badge.clock"
        }
    }
}
