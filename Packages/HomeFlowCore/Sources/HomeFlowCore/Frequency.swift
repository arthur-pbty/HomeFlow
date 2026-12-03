import Foundation

/// Unité d'une fréquence de nettoyage.
public enum FrequencyUnit: String, Codable, CaseIterable, Sendable, Identifiable {
    case day
    case week
    case month
    case year

    public var id: String { rawValue }

    /// Composant calendaire utilisé pour les calculs (jamais « 30 jours » pour un mois).
    public var calendarComponent: Calendar.Component {
        switch self {
        case .day: .day
        case .week: .weekOfYear
        case .month: .month
        case .year: .year
        }
    }

    /// Libellé au pluriel ou singulier selon la quantité.
    public func label(for value: Int) -> String {
        let plural = value > 1
        switch self {
        case .day: return plural ? "jours" : "jour"
        case .week: return plural ? "semaines" : "semaine"
        case .month: return "mois"
        case .year: return plural ? "ans" : "an"
        }
    }

    /// Durée approximative en jours, utilisée uniquement pour trier ou
    /// estimer un seuil — jamais pour calculer une échéance.
    public var approximateDays: Double {
        switch self {
        case .day: 1
        case .week: 7
        case .month: 30.44
        case .year: 365.25
        }
    }
}

/// Fréquence de nettoyage : « tous les `value` `unit` ».
public struct Frequency: Hashable, Codable, Sendable {
    public var value: Int
    public var unit: FrequencyUnit

    public static let maximumValue = 365

    public init(value: Int, unit: FrequencyUnit) {
        self.value = min(max(value, 1), Self.maximumValue)
        self.unit = unit
    }

    public static func days(_ value: Int) -> Frequency { Frequency(value: value, unit: .day) }
    public static func weeks(_ value: Int) -> Frequency { Frequency(value: value, unit: .week) }
    public static func months(_ value: Int) -> Frequency { Frequency(value: value, unit: .month) }
    public static func years(_ value: Int) -> Frequency { Frequency(value: value, unit: .year) }

    /// Fréquences proposées directement à l'utilisateur.
    public static let presets: [Frequency] = [
        .days(1), .days(2), .days(3), .days(4), .days(5), .days(7),
        .weeks(2), .weeks(3),
        .months(1), .months(2), .months(3), .months(6),
        .years(1)
    ]

    public var isPreset: Bool { Self.presets.contains(self) }

    public var dateComponents: DateComponents {
        var components = DateComponents()
        switch unit {
        case .day: components.day = value
        case .week: components.day = value * 7
        case .month: components.month = value
        case .year: components.year = value
        }
        return components
    }

    public var approximateDays: Double { Double(value) * unit.approximateDays }

    /// Libellé lisible : « Tous les jours », « Toutes les 2 semaines »…
    public var label: String {
        switch (unit, value) {
        case (.day, 1): return "Tous les jours"
        case (.week, 1): return "Toutes les semaines"
        case (.month, 1): return "Tous les mois"
        case (.year, 1): return "Tous les ans"
        case (.week, _): return "Toutes les \(value) semaines"
        default: return "Tous les \(value) \(unit.label(for: value))"
        }
    }

    /// Libellé court pour les listes : « 7 j », « 2 sem. », « 3 mois », « 1 an ».
    public var shortLabel: String {
        switch unit {
        case .day: return value == 1 ? "Quotidien" : "\(value) j"
        case .week: return value == 1 ? "Hebdo" : "\(value) sem."
        case .month: return value == 1 ? "Mensuel" : "\(value) mois"
        case .year: return value == 1 ? "Annuel" : "\(value) ans"
        }
    }
}

/// Heure de rappel (heure et minute locales).
public struct ReminderTime: Hashable, Codable, Sendable, Comparable {
    public var hour: Int
    public var minute: Int

    public init(hour: Int, minute: Int) {
        self.hour = min(max(hour, 0), 23)
        self.minute = min(max(minute, 0), 59)
    }

    public static let defaultTaskTime = ReminderTime(hour: 9, minute: 0)
    public static let defaultSummaryTime = ReminderTime(hour: 8, minute: 0)
    public static let defaultOverdueTime = ReminderTime(hour: 18, minute: 30)

    public var minutesSinceMidnight: Int { hour * 60 + minute }

    public static func < (lhs: ReminderTime, rhs: ReminderTime) -> Bool {
        lhs.minutesSinceMidnight < rhs.minutesSinceMidnight
    }

    /// Applique l'heure au jour de `date` dans le calendrier donné.
    /// Si l'heure n'existe pas ce jour-là (passage à l'heure d'été),
    /// la première heure valide suivante est retenue.
    public func applied(to date: Date, calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: date)
        return calendar.date(
            bySettingHour: hour, minute: minute, second: 0, of: day,
            matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward
        ) ?? day
    }

    public func components() -> DateComponents {
        DateComponents(hour: hour, minute: minute)
    }
}
