import Foundation
import HomeFlowCore
import Testing

/// Utilise l'API exactement comme l'app (sans `@testable`) : garantit que
/// tout ce dont l'app a besoin est bien public.
@Suite("API publique")
struct PublicAPITests {
    @Test func appFacingAPI() throws {
        let id = UUID()
        let engine = CleaningScheduleEngine(calendar: .current)
        let definition = TaskDefinition(roomID: id, name: "Douche", frequency: .days(7), initialLastCleanedAt: Date())
        let context = EvaluationContext(now: Date(), isFamilyMode: false, activeMembers: [], engine: engine)
        let evaluation = TaskEvaluator.evaluate(definition, logs: [], context: context)
        _ = TaskEvaluator.displayOrder((definition, evaluation), (definition, evaluation))
        _ = engine.nextDueDate(after: Date(), frequency: .months(1), reminderTime: ReminderTime(hour: 9, minute: 0))
        _ = engine.snoozeDate(for: .tomorrow, now: Date(), reminderTime: .defaultTaskTime)
        _ = engine.wasLate(cleanedAt: Date(), dueAt: nil)
        _ = engine.calendar
        _ = StatisticsCalculator.compute(tasks: [(definition, evaluation)], logs: [], now: Date(), calendar: .current)
        _ = StatisticsCalculator.dailyProgress(tasks: [evaluation])
        _ = RelativeDueFormatter().dueText(Date(), now: Date())
        _ = initials(of: "Alice")
        _ = FamilyRotationEngine.normalizedOrder([], knownMembers: [], appendMissing: false)
        _ = ConflictResolver.resolve(local: RecordVersion(modifiedAt: Date(), deviceID: "a"), server: RecordVersion(modifiedAt: Date(), deviceID: "b"))
        let plan = NotificationPlanner(calendar: .current).plan(
            candidates: [NotificationCandidate(taskID: id, taskName: "A", kind: .object, roomName: "B", effectiveDueDate: Date(), isActive: true, notificationsEnabled: true, responsibility: .everyone, responsibleName: nil)],
            preferences: NotificationPreferences(), now: Date()
        )
        _ = NotificationPlanner.diff(desired: plan.notifications, pendingIdentifiers: [])
        _ = WidgetSnapshot(generatedAt: Date(), householdName: "M", isFamilyMode: false, doneToday: 0, remainingToday: 0, overdueCount: 0,
                           items: [WidgetSnapshot.Item(id: id, name: "A", roomName: "B", roomSymbol: "c", roomColor: "sage", dueAt: nil, status: .upToDate, responsibleName: nil)])
        let export = HouseholdExport(
            exportedAt: Date(), householdName: "M", mode: "solo",
            rooms: [.init(id: id, name: "R", systemImage: "house", color: "sage", sortOrder: 0)],
            items: [.init(id: id, roomID: id, name: "I", kind: "object", frequencyValue: 1, frequencyUnit: "day", reminderHour: 9, reminderMinute: 0, lastCleanedAt: nil, nextDueAt: nil, notes: "", estimatedMinutes: nil, priority: 1, isActive: true, assignmentMode: "everyone", designatedMemberID: nil, rotationOrder: [])],
            members: [.init(id: id, displayName: "A", color: "sage", isActive: true, role: "admin")],
            history: [CleaningLogRecord(taskID: id, roomID: id, taskName: "I", roomName: "R", cleanedAt: Date(), recordedAt: Date())]
        )
        _ = try export.encoded()
        _ = RoomTemplateLibrary.all.first?.suggestions.first?.estimatedMinutes
        _ = Frequency.presets.first?.shortLabel
        #expect(Frequency.days(2).isPreset)
    }
}
