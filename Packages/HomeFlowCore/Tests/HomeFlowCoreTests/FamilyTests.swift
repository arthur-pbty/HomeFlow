import Foundation
import Testing
@testable import HomeFlowCore

@Suite("Mode famille : attribution et rotation")
struct FamilyTests {
    let arthur = UUID()
    let alice = UUID()
    let bob = UUID()
    var everyone: Set<UUID> { [arthur, alice, bob] }
    let engine = CleaningScheduleEngine(calendar: TestCalendar.paris)

    func context(now: Date = date(2026, 12, 4), active: Set<UUID>? = nil) -> EvaluationContext {
        EvaluationContext(now: now, isFamilyMode: true, activeMembers: active ?? everyone, engine: engine)
    }

    func shower(_ configure: (inout TaskDefinition) -> Void = { _ in }) -> TaskDefinition {
        var task = TaskDefinition(
            roomID: UUID(), name: "Douche", frequency: .days(7),
            initialLastCleanedAt: date(2026, 12, 1),
            assignmentMode: .rotation, rotationOrder: [arthur, alice, bob]
        )
        configure(&task)
        return task
    }

    @Test("Rotation : Arthur → Alice → Bob → Arthur")
    func rotationCycle() {
        let task = shower()
        var logs: [CleaningLogRecord] = []
        #expect(TaskEvaluator.evaluate(task, logs: logs, context: context()).responsibility == .member(arthur))

        logs.append(log(task: task.id, at: date(2026, 12, 4), by: arthur, responsible: arthur))
        #expect(TaskEvaluator.evaluate(task, logs: logs, context: context()).responsibility == .member(alice))

        logs.append(log(task: task.id, at: date(2026, 12, 11), by: alice, responsible: alice))
        #expect(TaskEvaluator.evaluate(task, logs: logs, context: context()).responsibility == .member(bob))

        logs.append(log(task: task.id, at: date(2026, 12, 18), by: bob, responsible: bob))
        #expect(TaskEvaluator.evaluate(task, logs: logs, context: context()).responsibility == .member(arthur))
    }

    @Test("Un report ne fait pas avancer la rotation")
    func snoozeDoesNotAdvance() {
        var task = shower()
        let logs = [log(task: task.id, at: date(2026, 12, 4), by: arthur, responsible: arthur)]
        task.snoozedUntil = date(2026, 12, 12, 9)
        task.snoozedAt = date(2026, 12, 11, 9)
        let evaluation = TaskEvaluator.evaluate(task, logs: logs, context: context(now: date(2026, 12, 11, 10)))
        #expect(evaluation.responsibility == .member(alice))
        #expect(evaluation.status == .snoozed)
    }

    @Test("Un autre membre nettoie à la place du responsable : la rotation avance depuis le responsable du cycle")
    func substituteCleaner() {
        let task = shower()
        // C'était le tour d'Alice, mais Bob l'a fait.
        let logs = [
            log(task: task.id, at: date(2026, 12, 4), by: arthur, responsible: arthur),
            log(task: task.id, at: date(2026, 12, 11), by: bob, responsible: alice)
        ]
        #expect(TaskEvaluator.evaluate(task, logs: logs, context: context()).responsibility == .member(bob))
    }

    @Test("Membre désactivé ou exclu : il est sauté dans la rotation")
    func inactiveMemberSkipped() {
        let task = shower()
        let logs = [log(task: task.id, at: date(2026, 12, 4), by: arthur, responsible: arthur)]
        // Alice désactivée → Bob.
        let inactive = TaskEvaluator.evaluate(task, logs: logs, context: context(active: [arthur, bob]))
        #expect(inactive.responsibility == .member(bob))
        // Alice exclue temporairement → Bob ; réintégrée → Alice.
        let excluded = shower { $0.rotationExcluded = [alice] }
        #expect(TaskEvaluator.evaluate(excluded, logs: logs.map { var l = $0; l.taskID = excluded.id; return l }, context: context()).responsibility == .member(bob))
        #expect(TaskEvaluator.evaluate(task, logs: logs, context: context()).responsibility == .member(alice))
    }

    @Test("Le dernier responsable a quitté la rotation : on reprend à la position suivante")
    func lastResponsibleRemovedFromOrder() {
        // Ordre complet conservé, Alice exclue alors qu'elle était la dernière responsable.
        let order = [arthur, alice, bob]
        #expect(FamilyRotationEngine.member(after: alice, order: order, excluded: [alice], activeMembers: everyone) == bob)
        // Membre inconnu de l'ordre → premier éligible.
        #expect(FamilyRotationEngine.member(after: UUID(), order: order, excluded: [], activeMembers: everyone) == arthur)
    }

    @Test("Personne de disponible : tâche sans responsable")
    func noEligibleMember() {
        let task = shower()
        #expect(TaskEvaluator.evaluate(task, logs: [], context: context(active: [])).responsibility == .unassigned)
        let empty = shower { $0.rotationOrder = [] }
        #expect(TaskEvaluator.evaluate(empty, logs: [], context: context()).responsibility == .unassigned)
    }

    @Test("Prochain responsable désigné manuellement, valable pour le cycle en cours seulement")
    func manualNext() {
        var task = shower()
        var logs = [log(task: task.id, at: date(2026, 12, 4), recordedAt: date(2026, 12, 4), by: arthur, responsible: arthur)]
        task.manualNextMember = bob
        task.manualNextSetAt = date(2026, 12, 5)
        #expect(TaskEvaluator.evaluate(task, logs: logs, context: context()).responsibility == .member(bob))

        // Bob nettoie : la rotation reprend après Bob → Arthur, la désignation manuelle est consommée.
        logs.append(log(task: task.id, at: date(2026, 12, 11), recordedAt: date(2026, 12, 11), by: bob, responsible: bob))
        #expect(TaskEvaluator.evaluate(task, logs: logs, context: context()).responsibility == .member(arthur))
    }

    @Test("Attribution : tout le monde, personne désignée, membre désigné inactif")
    func assignmentModes() {
        let common = shower { $0.assignmentMode = .everyone }
        #expect(TaskEvaluator.evaluate(common, logs: [], context: context()).responsibility == .everyone)

        let designated = shower { $0.assignmentMode = .designated; $0.designatedMember = alice }
        #expect(TaskEvaluator.evaluate(designated, logs: [], context: context()).responsibility == .member(alice))
        #expect(TaskEvaluator.evaluate(designated, logs: [], context: context(active: [arthur])).responsibility == .unassigned)

        let nobody = shower { $0.assignmentMode = .designated; $0.designatedMember = nil }
        #expect(TaskEvaluator.evaluate(nobody, logs: [], context: context()).responsibility == .unassigned)

        // En mode individuel, tout revient à « tout le monde ».
        let solo = EvaluationContext(now: date(2026, 12, 4), isFamilyMode: false, activeMembers: everyone, engine: engine)
        #expect(TaskEvaluator.evaluate(designated, logs: [], context: solo).responsibility == .everyone)
    }

    @Test("Deux membres valident presque simultanément : résultat identique sur tous les appareils")
    func concurrentCleanings() {
        let task = shower()
        let first = log(task: task.id, at: date(2026, 12, 4), by: arthur, responsible: arthur)
        // Avant synchronisation, Arthur et Alice voient tous deux Alice responsable.
        let byArthur = log(task: task.id, at: date(2026, 12, 11, 10, 0), by: arthur, responsible: alice)
        let byAlice = log(task: task.id, at: date(2026, 12, 11, 10, 2), by: alice, responsible: alice)

        let deviceA = TaskEvaluator.evaluate(task, logs: [first, byArthur, byAlice], context: context())
        let deviceB = TaskEvaluator.evaluate(task, logs: [byAlice, first, byArthur], context: context())
        #expect(deviceA == deviceB)
        #expect(deviceA.responsibility == .member(bob))
        #expect(deviceA.cleaningCount == 3)
        #expect(ConflictResolver.isNearDuplicate(byArthur, byAlice))
        #expect(!ConflictResolver.isNearDuplicate(first, byAlice))

        // Même instant exact : départage déterministe par identifiant.
        var twinA = byArthur
        var twinB = byAlice
        twinB.cleanedAt = twinA.cleanedAt
        twinB.recordedAt = twinA.recordedAt
        twinA.recordedAt = twinB.recordedAt
        let one = TaskEvaluator.evaluate(task, logs: [twinA, twinB], context: context())
        let two = TaskEvaluator.evaluate(task, logs: [twinB, twinA], context: context())
        #expect(one.latestLog == two.latestLog)
    }

    @Test("Normalisation de l'ordre de rotation")
    func normalizedOrder() {
        let removed = UUID()
        let result = FamilyRotationEngine.normalizedOrder([bob, removed, bob, arthur], knownMembers: [arthur, alice, bob], appendMissing: true)
        #expect(result == [bob, arthur, alice])
        let noAppend = FamilyRotationEngine.normalizedOrder([bob, removed], knownMembers: [arthur, bob], appendMissing: false)
        #expect(noAppend == [bob])
    }
}

@Suite("Conflits de synchronisation")
struct ConflictTests {
    @Test("La modification la plus récente l'emporte")
    func lastWriterWins() {
        let older = RecordVersion(modifiedAt: date(2026, 12, 4, 10), deviceID: "B")
        let newer = RecordVersion(modifiedAt: date(2026, 12, 4, 10, 1), deviceID: "A")
        #expect(ConflictResolver.resolve(local: newer, server: older) == .local)
        #expect(ConflictResolver.resolve(local: older, server: newer) == .server)
    }

    @Test("Égalité parfaite : départage déterministe et symétrique")
    func tieBreak() {
        let a = RecordVersion(modifiedAt: date(2026, 12, 4, 10), deviceID: "A")
        let b = RecordVersion(modifiedAt: date(2026, 12, 4, 10), deviceID: "B")
        // Sur l'appareil A, le serveur (B) gagne ; sur l'appareil B, B (local) gagne : même résultat final.
        #expect(ConflictResolver.resolve(local: a, server: b) == .server)
        #expect(ConflictResolver.resolve(local: b, server: a) == .local)
    }
}
