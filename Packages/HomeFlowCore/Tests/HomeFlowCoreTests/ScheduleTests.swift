import Foundation
import Testing
@testable import HomeFlowCore

@Suite("Calcul des échéances")
struct ScheduleTests {
    let engine = CleaningScheduleEngine(calendar: TestCalendar.paris)
    let nine = ReminderTime(hour: 9, minute: 0)

    @Test("Exemple de la douche : nettoyée en avance, l'échéance repart de la date réelle")
    func showerExample() {
        // Fréquence 7 jours, nettoyage initial le 3 décembre → échéance le 10.
        var input = ScheduleInput(frequency: .days(7), reminderTime: nine, initialLastCleanedAt: date(2026, 12, 3))
        #expect(components(engine.state(for: input).dueDate!) == components(date(2026, 12, 10, 9)))

        // Nettoyée finalement le 5 décembre → nouvelle échéance le 12.
        input.latestCleaningAt = date(2026, 12, 5, 20, 15)
        #expect(components(engine.state(for: input).dueDate!) == components(date(2026, 12, 12, 9)))
    }

    @Test("Nettoyage effectué en retard")
    func lateCleaning() {
        var input = ScheduleInput(frequency: .days(7), reminderTime: nine, initialLastCleanedAt: date(2026, 12, 3))
        #expect(engine.status(for: input, now: date(2026, 12, 14)) == .overdue)
        input.latestCleaningAt = date(2026, 12, 14, 18)
        #expect(components(engine.state(for: input).dueDate!) == components(date(2026, 12, 21, 9)))
        #expect(engine.status(for: input, now: date(2026, 12, 14, 19)) == .upToDate)
        #expect(engine.wasLate(cleanedAt: date(2026, 12, 14), dueAt: date(2026, 12, 10, 9)))
        #expect(!engine.wasLate(cleanedAt: date(2026, 12, 10, 22), dueAt: date(2026, 12, 10, 9)))
    }

    @Test("Les mois utilisent le calendrier, pas 30 jours", arguments: [
        (date(2026, 1, 31), Frequency.months(1), (2026, 2, 28)),
        (date(2028, 1, 31), Frequency.months(1), (2028, 2, 29)),
        (date(2026, 3, 15), Frequency.months(1), (2026, 4, 15)),
        (date(2026, 8, 31), Frequency.months(6), (2027, 2, 28)),
        (date(2026, 11, 30), Frequency.months(3), (2027, 2, 28)),
        (date(2028, 2, 29), Frequency.years(1), (2029, 2, 28)),
        (date(2026, 12, 20), Frequency.weeks(2), (2027, 1, 3))
    ])
    func calendarMonths(start: Date, frequency: Frequency, expected: (Int, Int, Int)) {
        let due = engine.nextDueDate(after: start, frequency: frequency, reminderTime: nine)
        let c = components(due)
        #expect(c.year == expected.0 && c.month == expected.1 && c.day == expected.2 && c.hour == 9)
    }

    @Test("Fréquences personnalisées")
    func customFrequencies() {
        let start = date(2026, 1, 10)
        #expect(components(engine.nextDueDate(after: start, frequency: .days(10), reminderTime: nine)).day == 20)
        #expect(components(engine.nextDueDate(after: start, frequency: .weeks(5), reminderTime: nine)) == components(date(2026, 2, 14, 9)))
        #expect(components(engine.nextDueDate(after: start, frequency: .months(18), reminderTime: nine)) == components(date(2027, 7, 10, 9)))
        // Valeurs hors limites ramenées dans l'intervalle autorisé.
        #expect(Frequency(value: 0, unit: .day).value == 1)
        #expect(Frequency(value: 10_000, unit: .day).value == Frequency.maximumValue)
    }

    @Test("Changement d'heure : passage à l'heure d'été et d'hiver")
    func daylightSaving() {
        // Heure d'été en France : 29 mars 2026 (2 h → 3 h).
        let beforeSpring = date(2026, 3, 28, 9)
        let due = engine.nextDueDate(after: beforeSpring, frequency: .days(1), reminderTime: nine)
        #expect(components(due) == components(date(2026, 3, 29, 9)))
        // 23 h de différence ce jour-là : on garde bien 9 h locale.
        #expect(due.timeIntervalSince(beforeSpring) == 23 * 3_600)

        // Heure inexistante (2 h 30 le 29 mars) : première heure valide suivante.
        let gap = engine.nextDueDate(after: date(2026, 3, 28), frequency: .days(1), reminderTime: ReminderTime(hour: 2, minute: 30))
        #expect(components(gap).day == 29 && components(gap).hour == 3)

        // Heure d'hiver : 25 octobre 2026 (3 h → 2 h).
        let autumn = engine.nextDueDate(after: date(2026, 10, 24, 9), frequency: .weeks(1), reminderTime: nine)
        #expect(components(autumn) == components(date(2026, 10, 31, 9)))
    }

    @Test("Changement de fuseau horaire : l'échéance suit le jour local")
    func timeZoneChange() {
        let tokyo = CleaningScheduleEngine(calendar: TestCalendar.make("Asia/Tokyo"))
        // 23 h à Paris le 3 décembre = 7 h le 4 décembre à Tokyo.
        let cleaned = date(2026, 12, 3, 23)
        let parisDue = engine.nextDueDate(after: cleaned, frequency: .days(1), reminderTime: nine)
        let tokyoDue = tokyo.nextDueDate(after: cleaned, frequency: .days(1), reminderTime: nine)
        #expect(components(parisDue).day == 4)
        #expect(components(tokyoDue, calendar: TestCalendar.make("Asia/Tokyo")).day == 5)
        #expect(components(tokyoDue, calendar: TestCalendar.make("Asia/Tokyo")).hour == 9)
    }

    @Test("Première échéance choisie directement")
    func firstDueDate() {
        var input = ScheduleInput(frequency: .months(1), reminderTime: nine, firstDueDate: date(2026, 12, 20, 9))
        #expect(engine.state(for: input).dueDate == date(2026, 12, 20, 9))
        #expect(engine.state(for: input).lastCleanedAt == nil)
        // Après un nettoyage, la première échéance n'a plus d'effet.
        input.latestCleaningAt = date(2026, 12, 18)
        #expect(components(engine.state(for: input).dueDate!) == components(date(2027, 1, 18, 9)))
    }

    @Test("Sans date de dernier nettoyage ni échéance : statut « sans échéance »")
    func noDueDate() {
        let input = ScheduleInput(frequency: .days(7))
        #expect(engine.state(for: input).dueDate == nil)
        #expect(engine.status(for: input, now: date(2026, 12, 4)) == .noDueDate)
    }

    @Test("Statuts : retard, aujourd'hui, bientôt, à jour, désactivé")
    func statuses() {
        let input = ScheduleInput(frequency: .days(7), reminderTime: nine, initialLastCleanedAt: date(2026, 12, 3))
        #expect(engine.status(for: input, now: date(2026, 12, 4)) == .upToDate)
        #expect(engine.status(for: input, now: date(2026, 12, 8)) == .soon)
        #expect(engine.status(for: input, now: date(2026, 12, 10, 7)) == .dueToday)
        #expect(engine.status(for: input, now: date(2026, 12, 10, 23)) == .dueToday)
        #expect(engine.status(for: input, now: date(2026, 12, 11, 0, 5)) == .overdue)
        var disabled = input
        disabled.isActive = false
        #expect(engine.status(for: disabled, now: date(2026, 12, 20)) == .disabled)
    }

    @Test("Un report décale le rappel sans toucher au dernier nettoyage ni à la fréquence")
    func snoozeIsNotCleaning() {
        let now = date(2026, 12, 11, 10)
        var input = ScheduleInput(frequency: .days(7), reminderTime: nine, initialLastCleanedAt: date(2026, 12, 3))
        let before = engine.state(for: input)
        #expect(engine.status(for: input, now: now) == .overdue)

        input.snoozedUntil = engine.snoozeDate(for: .tomorrow, now: now, reminderTime: nine)
        input.snoozedAt = now
        let after = engine.state(for: input)
        #expect(after.lastCleanedAt == before.lastCleanedAt)
        #expect(after.dueDate == before.dueDate)
        #expect(input.frequency == .days(7))
        #expect(components(after.effectiveDueDate!) == components(date(2026, 12, 12, 9)))
        #expect(engine.status(for: input, now: now) == .snoozed)
        // Le report échu redevient une tâche à faire aujourd'hui.
        #expect(engine.status(for: input, now: date(2026, 12, 12, 10)) == .dueToday)
    }

    @Test("Un nettoyage après un report annule le report")
    func cleaningClearsSnooze() {
        var input = ScheduleInput(frequency: .days(7), reminderTime: nine, initialLastCleanedAt: date(2026, 12, 3))
        input.snoozedUntil = date(2026, 12, 13, 9)
        input.snoozedAt = date(2026, 12, 11, 10)
        input.latestCleaningAt = date(2026, 12, 11, 18)
        let state = engine.state(for: input)
        #expect(state.activeSnooze == nil)
        #expect(components(state.effectiveDueDate!) == components(date(2026, 12, 18, 9)))
    }

    @Test("Reports rapides")
    func quickSnoozes() {
        let now = date(2026, 12, 4, 10, 30)
        #expect(engine.snoozeDate(for: .oneHour, now: now, reminderTime: nine) == date(2026, 12, 4, 11, 30))
        #expect(engine.snoozeDate(for: .threeHours, now: now, reminderTime: nine) == date(2026, 12, 4, 13, 30))
        #expect(engine.snoozeDate(for: .tomorrow, now: now, reminderTime: nine) == date(2026, 12, 5, 9))
        #expect(engine.snoozeDate(for: .inTwoDays, now: now, reminderTime: nine) == date(2026, 12, 6, 9))
        #expect(engine.snoozeDate(for: .custom(date(2026, 12, 25, 8)), now: now, reminderTime: nine) == date(2026, 12, 25, 8))
    }

    @Test("Modifier la fréquence recalcule l'échéance depuis le dernier nettoyage")
    func frequencyChange() {
        var input = ScheduleInput(frequency: .days(7), reminderTime: nine, latestCleaningAt: date(2026, 12, 1))
        #expect(components(engine.state(for: input).dueDate!).day == 8)
        input.frequency = .days(3)
        #expect(components(engine.state(for: input).dueDate!).day == 4)
        input.reminderTime = ReminderTime(hour: 19, minute: 45)
        #expect(components(engine.state(for: input).dueDate!) == components(date(2026, 12, 4, 19, 45)))
    }

    @Test("Nettoyage saisi à une date passée")
    func backdatedCleaning() {
        let task = TaskDefinition(roomID: UUID(), name: "Four", frequency: .months(1), reminderTime: nine, initialLastCleanedAt: date(2026, 10, 1))
        let context = EvaluationContext(now: date(2026, 12, 4), isFamilyMode: false, activeMembers: [], engine: engine)
        // Saisi aujourd'hui, mais effectué le 20 novembre.
        let entry = log(task: task.id, at: date(2026, 11, 20), recordedAt: date(2026, 12, 4))
        let evaluation = TaskEvaluator.evaluate(task, logs: [entry], context: context)
        #expect(evaluation.schedule.lastCleanedAt == date(2026, 11, 20))
        #expect(components(evaluation.schedule.dueDate!) == components(date(2026, 12, 20, 9)))
        #expect(!evaluation.cleanedToday)
    }

    @Test("Corriger ou annuler un nettoyage recalcule l'échéance")
    func correctionAndUndo() {
        let task = TaskDefinition(roomID: UUID(), name: "Lavabo", frequency: .days(3), reminderTime: nine, initialLastCleanedAt: date(2026, 11, 28))
        let context = EvaluationContext(now: date(2026, 12, 4), isFamilyMode: false, activeMembers: [], engine: engine)
        var entry = log(task: task.id, at: date(2026, 12, 4, 8))
        #expect(components(TaskEvaluator.evaluate(task, logs: [entry], context: context).schedule.dueDate!).day == 7)
        entry.cleanedAt = date(2026, 12, 2, 8)
        #expect(components(TaskEvaluator.evaluate(task, logs: [entry], context: context).schedule.dueDate!).day == 5)
        // Annulation : retour à la date déclarée initialement.
        let undone = TaskEvaluator.evaluate(task, logs: [], context: context)
        #expect(components(undone.schedule.dueDate!) == components(date(2026, 12, 1, 9)))
        #expect(undone.status == .overdue)
    }

    @Test("Tâche déjà terminée : un second nettoyage le même jour repart de la date la plus récente")
    func alreadyDone() {
        let task = TaskDefinition(roomID: UUID(), name: "Plan de travail", frequency: .days(1), reminderTime: nine)
        let context = EvaluationContext(now: date(2026, 12, 4, 20), isFamilyMode: false, activeMembers: [], engine: engine)
        let logs = [log(task: task.id, at: date(2026, 12, 4, 8)), log(task: task.id, at: date(2026, 12, 4, 19))]
        let evaluation = TaskEvaluator.evaluate(task, logs: logs, context: context)
        #expect(evaluation.cleaningCount == 2)
        #expect(evaluation.cleanedToday)
        #expect(components(evaluation.schedule.dueDate!) == components(date(2026, 12, 5, 9)))
        #expect(evaluation.status == .soon)
    }
}

@Suite("Libellés")
struct FormattingTests {
    let formatter = RelativeDueFormatter(calendar: TestCalendar.paris)

    @Test func frequencyLabels() {
        #expect(Frequency.days(1).label == "Tous les jours")
        #expect(Frequency.days(3).label == "Tous les 3 jours")
        #expect(Frequency.weeks(2).label == "Toutes les 2 semaines")
        #expect(Frequency.months(1).label == "Tous les mois")
        #expect(Frequency.months(6).label == "Tous les 6 mois")
        #expect(Frequency.years(1).label == "Tous les ans")
        #expect(Frequency.presets.count == 13)
    }

    @Test func relativeTexts() {
        let now = date(2026, 12, 4)
        #expect(formatter.dueText(date(2026, 12, 4, 20), now: now) == "Aujourd'hui")
        #expect(formatter.dueText(date(2026, 12, 5), now: now) == "Demain")
        #expect(formatter.dueText(date(2026, 12, 8), now: now) == "Dans 4 jours")
        #expect(formatter.dueText(date(2026, 12, 1), now: now) == "En retard de 3 jours")
        #expect(formatter.pastText(date(2026, 12, 3), now: now) == "Hier")
        #expect(formatter.pastText(nil, now: now) == "Jamais nettoyé")
        #expect(initials(of: "Alice Martin") == "AM")
        #expect(initials(of: "bob") == "B")
    }
}
