import Foundation
import Testing
@testable import HomeFlowCore

@Suite("Planification des notifications")
struct NotificationPlannerTests {
    let planner = NotificationPlanner(calendar: TestCalendar.paris)
    let now = date(2026, 12, 4, 10)

    func candidate(_ name: String, due: Date?, responsibility: Responsibility = .everyone, enabled: Bool = true, active: Bool = true) -> NotificationCandidate {
        NotificationCandidate(taskID: UUID(), taskName: name, roomName: "Cuisine", effectiveDueDate: due, isActive: active, notificationsEnabled: enabled, responsibility: responsibility)
    }

    @Test("Rappel d'élément programmé à l'échéance avec un identifiant stable")
    func taskReminder() {
        let item = candidate("Four", due: date(2026, 12, 6, 9))
        let plan = planner.plan(candidates: [item], preferences: NotificationPreferences(dailySummaryEnabled: false, overdueRemindersEnabled: false), now: now)
        #expect(plan.notifications.count == 1)
        let n = plan.notifications[0]
        #expect(n.id == "task.\(item.taskID.uuidString)")
        #expect(NotificationPlanner.taskID(fromIdentifier: n.id) == item.taskID)
        #expect(n.fireDate == date(2026, 12, 6, 9))
        #expect(n.body == "Il est temps de nettoyer « Four ».")
    }

    @Test("Éléments ou pièces désactivés : aucune notification")
    func disabledTasks() {
        let plan = planner.plan(
            candidates: [candidate("A", due: date(2026, 12, 6), enabled: false), candidate("B", due: date(2026, 12, 6), active: false)],
            preferences: NotificationPreferences(), now: now
        )
        #expect(plan.notifications.isEmpty)
    }

    @Test("Ne dépasse jamais la limite d'iOS et garde les échéances les plus proches")
    func respectsLimit() {
        let many = (1...200).map { candidate("Tâche \($0)", due: now.addingTimeInterval(Double($0) * 3_600)) }
        let plan = planner.plan(candidates: many, preferences: NotificationPreferences(), now: now)
        #expect(plan.notifications.count <= NotificationPlanner.defaultBudget)
        #expect(plan.notifications.count <= NotificationPlanner.systemLimit)
        #expect(plan.isTruncated)
        let tasks = plan.notifications.filter { $0.kind == .task }
        #expect(tasks.first?.title == "Tâche 1")
        #expect(tasks.map(\.fireDate) == tasks.map(\.fireDate).sorted())
        // Les résumés quotidiens restent programmés malgré la saturation.
        #expect(plan.notifications.contains { $0.kind == .dailySummary })
    }

    @Test("Résumé quotidien : nombre de tâches et de pièces")
    func dailySummary() {
        var a = candidate("Douche", due: date(2026, 12, 5, 9)); a.roomName = "Salle de bain"
        var b = candidate("Lavabo", due: date(2026, 12, 5, 9)); b.roomName = "Salle de bain"
        let c = candidate("Évier", due: date(2026, 12, 3, 9))
        let plan = planner.plan(candidates: [a, b, c], preferences: NotificationPreferences(taskRemindersEnabled: false, overdueRemindersEnabled: false), now: now)
        let tomorrow = plan.notifications.first { $0.id == "summary.2026-12-05" }
        #expect(tomorrow?.fireDate == date(2026, 12, 5, 8))
        #expect(tomorrow?.body.hasPrefix("Aujourd'hui, 3 tâches sont prévues dans 2 pièces.") == true)
        // Le résumé d'aujourd'hui (8 h) est déjà passé : pas de notification.
        #expect(!plan.notifications.contains { $0.id == "summary.2026-12-04" })
    }

    @Test("Rappel de retard groupé")
    func overdueDigest() {
        let late = candidate("Four", due: date(2026, 12, 1, 9))
        let plan = planner.plan(candidates: [late], preferences: NotificationPreferences(dailySummaryEnabled: false), now: now)
        let digest = plan.notifications.filter { $0.kind == .overdueDigest }
        #expect(digest.count == NotificationPlanner.overdueDigestDays)
        #expect(digest.first?.fireDate == date(2026, 12, 4, 18, 30))
        // L'échéance passée n'est pas reprogrammée comme rappel d'élément.
        #expect(!plan.notifications.contains { $0.kind == .task })
    }

    @Test("Mode famille : seules les tâches du membre de l'appareil sont notifiées")
    func familyFiltering() {
        let alice = UUID(), bob = UUID()
        var mine = candidate("Douche", due: date(2026, 12, 6, 9), responsibility: .member(alice))
        mine.responsibleName = "Alice"
        let others = candidate("Poubelles", due: date(2026, 12, 6, 9), responsibility: .member(bob))
        let shared = candidate("Aspirateur", due: date(2026, 12, 6, 9), responsibility: .everyone)
        var prefs = NotificationPreferences(dailySummaryEnabled: false, overdueRemindersEnabled: false, isFamilyMode: true, deviceMemberID: alice, deviceMemberName: "Alice")
        var plan = planner.plan(candidates: [mine, others, shared], preferences: prefs, now: now)
        #expect(Set(plan.notifications.map(\.title)) == ["Douche", "Aspirateur"])
        #expect(plan.notifications.first { $0.title == "Douche" }?.body == "Alice, c'est à ton tour : « Douche ».")

        prefs.includeSharedTasks = false
        plan = planner.plan(candidates: [mine, others, shared], preferences: prefs, now: now)
        #expect(plan.notifications.map(\.title) == ["Douche"])
    }

    @Test("Notifications obsolètes supprimées, notifications étrangères conservées")
    func diff() {
        let keep = PlannedNotification(id: "task.A", kind: .task, fireDate: now, title: "", body: "", threadID: "")
        let result = NotificationPlanner.diff(desired: [keep], pendingIdentifiers: ["task.A", "task.B", "summary.2026-12-01", "autre"])
        #expect(result.toRemove == ["summary.2026-12-01", "task.B"])
    }

    @Test("Notifications désactivées globalement (refus) : plan vide")
    func everythingOff() {
        let prefs = NotificationPreferences(taskRemindersEnabled: false, dailySummaryEnabled: false, overdueRemindersEnabled: false)
        #expect(planner.plan(candidates: [candidate("A", due: date(2026, 12, 6))], preferences: prefs, now: now).notifications.isEmpty)
    }
}

@Suite("Statistiques et historique")
struct StatisticsTests {
    let calendar = TestCalendar.paris
    let engine = CleaningScheduleEngine(calendar: TestCalendar.paris)

    @Test("Compteurs semaine / mois, pièces, retards, répartition par membre")
    func householdStats() {
        let now = date(2026, 12, 10, 12) // jeudi
        let kitchen = UUID(), bath = UUID()
        let alice = UUID(), bob = UUID()
        let oven = TaskDefinition(roomID: kitchen, name: "Four", frequency: .days(7), initialLastCleanedAt: date(2026, 11, 20), assignmentMode: .designated, designatedMember: alice)
        let sink = TaskDefinition(roomID: bath, name: "Lavabo", frequency: .days(30), initialLastCleanedAt: date(2026, 12, 9))
        var logs = [
            CleaningLogRecord(taskID: oven.id, roomID: kitchen, taskName: "Four", roomName: "Cuisine", cleanedAt: date(2026, 12, 8), recordedAt: date(2026, 12, 8), performedBy: alice, dueAt: date(2026, 12, 1, 9)),
            CleaningLogRecord(taskID: sink.id, roomID: bath, taskName: "Lavabo", roomName: "Salle de bain", cleanedAt: date(2026, 12, 9), recordedAt: date(2026, 12, 9), performedBy: bob),
            CleaningLogRecord(taskID: sink.id, roomID: bath, taskName: "Lavabo", roomName: "Salle de bain", cleanedAt: date(2026, 12, 2), recordedAt: date(2026, 12, 2), performedBy: bob),
            CleaningLogRecord(taskID: oven.id, roomID: kitchen, taskName: "Four", roomName: "Cuisine", cleanedAt: date(2026, 11, 25), recordedAt: date(2026, 11, 25), performedBy: alice)
        ]
        // Une entrée future (date erronée) n'est jamais comptée.
        logs.append(CleaningLogRecord(taskID: oven.id, roomID: kitchen, taskName: "Four", roomName: "Cuisine", cleanedAt: date(2027, 1, 1), recordedAt: now))

        let context = EvaluationContext(now: now, isFamilyMode: true, activeMembers: [alice, bob], engine: engine)
        let tasks = [oven, sink].map { ($0, TaskEvaluator.evaluate($0, logs: logs.filter { $0.cleanedAt <= now }, context: context)) }
        let stats = StatisticsCalculator.compute(tasks: tasks, logs: logs, now: now, calendar: calendar)

        #expect(stats.cleaningsThisWeek == 2)   // 8 et 9 décembre (semaine du lundi 7)
        #expect(stats.cleaningsThisMonth == 3)
        #expect(stats.cleaningsLastSevenDays.count == 7)
        #expect(stats.cleaningsLastSevenDays.map(\.count).reduce(0, +) == 2)
        // Égalité (2 nettoyages chacune sur 30 jours) : départage alphabétique.
        #expect(stats.topRooms.map(\.value) == [2, 2])
        #expect(stats.topRooms.first?.label == "Cuisine")
        #expect(stats.mostOftenLate.first?.label == "Four")
        #expect(stats.cleaningsByMember[alice] == 2)
        #expect(stats.cleaningsByMember[bob] == 2)
        #expect(stats.assignedTasksByMember[alice] == 1)
        #expect(stats.sharedTaskCount == 1)
        #expect(stats.upToDateRatio == 1)
    }

    @Test("Progression du jour")
    func dailyProgress() {
        let now = date(2026, 12, 10, 12)
        let context = EvaluationContext(now: now, isFamilyMode: false, activeMembers: [], engine: engine)
        let done = TaskDefinition(roomID: UUID(), name: "A", frequency: .days(1), initialLastCleanedAt: date(2026, 12, 9))
        let todo = TaskDefinition(roomID: UUID(), name: "B", frequency: .days(1), initialLastCleanedAt: date(2026, 12, 9))
        let late = TaskDefinition(roomID: UUID(), name: "C", frequency: .days(1), initialLastCleanedAt: date(2026, 12, 1))
        let logs = [log(task: done.id, at: date(2026, 12, 10, 8))]
        let evaluations = [done, todo, late].map { TaskEvaluator.evaluate($0, logs: logs, context: context) }
        let progress = StatisticsCalculator.dailyProgress(tasks: evaluations)
        #expect(progress.done == 1)
        #expect(progress.remaining == 2)
        #expect(abs(progress.ratio - 1.0 / 3.0) < 0.0001)
    }

    @Test("Tri d'affichage : retard, aujourd'hui, priorité")
    func displayOrder() {
        let now = date(2026, 12, 10, 12)
        let context = EvaluationContext(now: now, isFamilyMode: false, activeMembers: [], engine: engine)
        let today = TaskDefinition(roomID: UUID(), name: "Aujourd'hui", frequency: .days(1), initialLastCleanedAt: date(2026, 12, 9))
        let urgent = TaskDefinition(roomID: UUID(), name: "Urgent", frequency: .days(1), initialLastCleanedAt: date(2026, 12, 9), priority: .high)
        let late = TaskDefinition(roomID: UUID(), name: "Retard", frequency: .days(1), initialLastCleanedAt: date(2026, 12, 1))
        let sorted = [today, urgent, late]
            .map { ($0, TaskEvaluator.evaluate($0, logs: [], context: context)) }
            .sorted(by: TaskEvaluator.displayOrder)
            .map(\.0.name)
        #expect(sorted == ["Retard", "Urgent", "Aujourd'hui"])
    }

    @Test("Export JSON aller-retour")
    func exportRoundTrip() throws {
        let entry = log(task: UUID(), at: date(2026, 12, 4))
        let export = HouseholdExport(exportedAt: date(2026, 12, 4), householdName: "Maison", mode: "family", rooms: [], items: [], members: [], history: [entry])
        let decoded = try HouseholdExport.decode(export.encoded())
        #expect(decoded.householdName == "Maison")
        #expect(decoded.history.first?.id == entry.id)
        #expect(decoded.formatVersion == 1)
    }

    @Test("Modèles prédéfinis complets et cohérents")
    func templates() {
        let names = Set(RoomTemplateLibrary.all.map(\.name))
        for expected in ["Cuisine", "Salon", "Salle à manger", "Chambre", "Chambre d'enfant", "Salle de bain", "Toilettes", "Entrée", "Bureau", "Buanderie", "Garage", "Cave", "Terrasse", "Balcon", "Jardin"] {
            #expect(names.contains(expected), "Modèle manquant : \(expected)")
        }
        #expect(Set(RoomTemplateLibrary.all.map(\.id)).count == RoomTemplateLibrary.all.count)
        for template in RoomTemplateLibrary.all {
            #expect(!template.suggestions.isEmpty)
            #expect(Set(template.suggestions.map(\.id)).count == template.suggestions.count, "Doublon dans \(template.name)")
        }
        let kitchen = RoomTemplateLibrary.template(id: "kitchen")!
        #expect(kitchen.suggestions.contains { $0.name == "Réfrigérateur" })
    }
}
