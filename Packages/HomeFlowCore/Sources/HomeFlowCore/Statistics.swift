import Foundation

/// Statistiques calculées à partir de l'historique réel.
///
/// Les chiffres par membre sont présentés comme une répartition, sans
/// classement ni comparaison culpabilisante.
public struct HouseholdStatistics: Hashable, Sendable {
    public struct Count: Hashable, Sendable, Identifiable {
        public var id: String
        public var label: String
        public var value: Int
    }

    public var cleaningsThisWeek: Int
    public var cleaningsThisMonth: Int
    public var cleaningsLastSevenDays: [DayCount]
    /// Part des éléments actifs qui ne sont pas en retard (0…1).
    public var upToDateRatio: Double
    public var activeTaskCount: Int
    public var topRooms: [Count]
    public var mostOftenLate: [Count]
    public var cleaningsByMember: [UUID: Int]
    public var assignedTasksByMember: [UUID: Int]
    public var sharedTaskCount: Int

    public struct DayCount: Hashable, Sendable, Identifiable {
        public var day: Date
        public var count: Int
        public var id: Date { day }
    }
}

public enum StatisticsCalculator {
    public static func compute(
        tasks: [(definition: TaskDefinition, evaluation: TaskEvaluation)],
        logs: [CleaningLogRecord],
        now: Date,
        calendar: Calendar,
        limit: Int = 5
    ) -> HouseholdStatistics {
        let weekStart = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        let monthStart = calendar.dateInterval(of: .month, for: now)?.start ?? calendar.startOfDay(for: now)
        let past = logs.filter { $0.cleanedAt <= now }

        let thisWeek = past.filter { $0.cleanedAt >= weekStart }.count
        let thisMonth = past.filter { $0.cleanedAt >= monthStart }.count

        let today = calendar.startOfDay(for: now)
        var days: [HouseholdStatistics.DayCount] = []
        for offset in stride(from: 6, through: 0, by: -1) {
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let count = past.filter { calendar.isDate($0.cleanedAt, inSameDayAs: day) }.count
            days.append(.init(day: day, count: count))
        }

        let active = tasks.filter { $0.evaluation.status != .disabled }
        let notLate = active.filter { $0.evaluation.status != .overdue }.count
        let ratio = active.isEmpty ? 1 : Double(notLate) / Double(active.count)

        // Pièces les plus entretenues sur 30 jours.
        let since = calendar.date(byAdding: .day, value: -30, to: now) ?? now
        var roomCounts: [UUID: (String, Int)] = [:]
        for log in past where log.cleanedAt >= since {
            let current = roomCounts[log.roomID] ?? (log.roomName, 0)
            roomCounts[log.roomID] = (current.0, current.1 + 1)
        }
        let topRooms = roomCounts
            .map { HouseholdStatistics.Count(id: $0.key.uuidString, label: $0.value.0, value: $0.value.1) }
            .sorted { ($0.value, $1.label) > ($1.value, $0.label) }
            .prefix(limit)

        // Éléments le plus souvent nettoyés en retard, plus ceux en retard actuellement.
        let engine = CleaningScheduleEngine(calendar: calendar)
        var lateCounts: [UUID: (String, Int)] = [:]
        for log in past where engine.wasLate(cleanedAt: log.cleanedAt, dueAt: log.dueAt) {
            let current = lateCounts[log.taskID] ?? (log.taskName, 0)
            lateCounts[log.taskID] = (current.0, current.1 + 1)
        }
        for item in active where item.evaluation.status == .overdue {
            let current = lateCounts[item.definition.id] ?? (item.definition.name, 0)
            lateCounts[item.definition.id] = (item.definition.name, current.1 + 1)
        }
        let mostLate = lateCounts
            .map { HouseholdStatistics.Count(id: $0.key.uuidString, label: $0.value.0, value: $0.value.1) }
            .sorted { ($0.value, $1.label) > ($1.value, $0.label) }
            .prefix(limit)

        var byMember: [UUID: Int] = [:]
        for log in past {
            if let member = log.performedBy { byMember[member, default: 0] += 1 }
        }

        var assigned: [UUID: Int] = [:]
        var shared = 0
        for item in active {
            switch item.evaluation.responsibility {
            case .member(let id): assigned[id, default: 0] += 1
            case .everyone, .unassigned: shared += 1
            }
        }

        return HouseholdStatistics(
            cleaningsThisWeek: thisWeek,
            cleaningsThisMonth: thisMonth,
            cleaningsLastSevenDays: days,
            upToDateRatio: ratio,
            activeTaskCount: active.count,
            topRooms: Array(topRooms),
            mostOftenLate: Array(mostLate),
            cleaningsByMember: byMember,
            assignedTasksByMember: assigned,
            sharedTaskCount: shared
        )
    }

    /// Progression du jour : nettoyages faits aujourd'hui sur (faits + restant à faire aujourd'hui).
    public static func dailyProgress(tasks: [TaskEvaluation]) -> (done: Int, remaining: Int, ratio: Double) {
        let done = tasks.filter(\.cleanedToday).count
        let remaining = tasks.filter { $0.status.needsAction }.count
        let total = done + remaining
        return (done, remaining, total == 0 ? 1 : Double(done) / Double(total))
    }
}
