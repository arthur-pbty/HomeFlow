import Foundation
@testable import HomeFlowCore

enum TestCalendar {
    static func make(_ identifier: String = "Europe/Paris") -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: identifier)!
        calendar.locale = Locale(identifier: "fr_FR")
        calendar.firstWeekday = 2
        return calendar
    }

    static let paris = make()
}

/// Construit une date locale dans le calendrier donné.
func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0, calendar: Calendar = TestCalendar.paris) -> Date {
    calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

func components(_ date: Date, calendar: Calendar = TestCalendar.paris) -> DateComponents {
    calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
}

func log(task: UUID, room: UUID = UUID(), at cleanedAt: Date, recordedAt: Date? = nil, by member: UUID? = nil, responsible: UUID? = nil, dueAt: Date? = nil) -> CleaningLogRecord {
    CleaningLogRecord(
        taskID: task, roomID: room, taskName: "Élément", roomName: "Pièce",
        cleanedAt: cleanedAt, recordedAt: recordedAt ?? cleanedAt,
        performedBy: member, responsible: responsible, dueAt: dueAt
    )
}
