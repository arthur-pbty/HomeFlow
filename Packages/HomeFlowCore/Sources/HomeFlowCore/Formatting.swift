import Foundation

/// Formulations relatives en français (« Aujourd'hui », « Dans 3 jours »…).
public struct RelativeDueFormatter: Sendable {
    public var calendar: Calendar

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    public func dayDistance(from now: Date, to date: Date) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
    }

    /// Texte décrivant une échéance par rapport à `now`.
    public func dueText(_ due: Date?, now: Date) -> String {
        guard let due else { return "Sans échéance" }
        let days = dayDistance(from: now, to: due)
        switch days {
        case ..<(-1): return "En retard de \(-days) jours"
        case -1: return "Prévu hier"
        case 0: return "Aujourd'hui"
        case 1: return "Demain"
        case 2...13: return "Dans \(days) jours"
        default:
            let weeks = days / 7
            if days < 60 { return "Dans \(weeks) semaines" }
            let months = calendar.dateComponents([.month], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: due)).month ?? 0
            return months >= 12 ? "Dans plus d'un an" : "Dans \(max(months, 2)) mois"
        }
    }

    /// Texte décrivant un nettoyage passé.
    public func pastText(_ date: Date?, now: Date) -> String {
        guard let date else { return "Jamais nettoyé" }
        let days = -dayDistance(from: now, to: date)
        switch days {
        case ..<0: return "Prévu"
        case 0: return "Aujourd'hui"
        case 1: return "Hier"
        case 2...13: return "Il y a \(days) jours"
        default:
            if days < 60 { return "Il y a \(days / 7) semaines" }
            return "Il y a \(days / 30) mois"
        }
    }
}

/// Initiales d'un nom affiché (« Alice Martin » → « AM »).
public func initials(of name: String) -> String {
    let parts = name.split(whereSeparator: { $0 == " " || $0 == "-" }).prefix(2)
    let letters = parts.compactMap(\.first).map { String($0).uppercased() }
    return letters.isEmpty ? "?" : letters.joined()
}
