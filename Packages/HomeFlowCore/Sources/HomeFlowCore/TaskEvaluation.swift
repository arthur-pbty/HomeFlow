import Foundation

/// Nature d'un élément : objet physique ou tâche générale.
public enum ItemKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case object
    case task

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .object: "Objet"
        case .task: "Tâche"
        }
    }
}

/// Priorité facultative d'un élément.
public enum TaskPriority: Int, Codable, CaseIterable, Sendable, Identifiable, Comparable {
    case low = 0
    case normal = 1
    case high = 2

    public var id: Int { rawValue }

    public var label: String {
        switch self {
        case .low: "Basse"
        case .normal: "Normale"
        case .high: "Haute"
        }
    }

    public static func < (lhs: TaskPriority, rhs: TaskPriority) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Entrée d'historique, sous forme de valeur.
public struct CleaningLogRecord: Hashable, Codable, Sendable, Identifiable {
    public var id: UUID
    public var taskID: UUID
    public var roomID: UUID
    public var taskName: String
    public var roomName: String
    /// Date réelle du nettoyage (modifiable par l'utilisateur).
    public var cleanedAt: Date
    /// Moment où l'entrée a été saisie.
    public var recordedAt: Date
    public var performedBy: UUID?
    /// Responsable du cycle au moment du nettoyage (sert à la rotation).
    public var responsible: UUID?
    /// Échéance du cycle au moment du nettoyage (sert aux statistiques de retard).
    public var dueAt: Date?
    public var note: String

    public init(
        id: UUID = UUID(), taskID: UUID, roomID: UUID, taskName: String, roomName: String,
        cleanedAt: Date, recordedAt: Date, performedBy: UUID? = nil, responsible: UUID? = nil,
        dueAt: Date? = nil, note: String = ""
    ) {
        self.id = id
        self.taskID = taskID
        self.roomID = roomID
        self.taskName = taskName
        self.roomName = roomName
        self.cleanedAt = cleanedAt
        self.recordedAt = recordedAt
        self.performedBy = performedBy
        self.responsible = responsible
        self.dueAt = dueAt
        self.note = note
    }
}

/// Définition d'un élément, sous forme de valeur (indépendante du stockage).
public struct TaskDefinition: Hashable, Sendable, Identifiable {
    public var id: UUID
    public var roomID: UUID
    public var name: String
    public var kind: ItemKind
    public var frequency: Frequency
    public var reminderTime: ReminderTime
    public var initialLastCleanedAt: Date?
    public var firstDueDate: Date?
    public var snoozedUntil: Date?
    public var snoozedAt: Date?
    public var isActive: Bool
    public var notificationsEnabled: Bool
    public var priority: TaskPriority
    public var assignmentMode: AssignmentMode
    public var designatedMember: UUID?
    public var rotationOrder: [UUID]
    public var rotationExcluded: Set<UUID>
    public var manualNextMember: UUID?
    public var manualNextSetAt: Date?

    public init(
        id: UUID = UUID(), roomID: UUID, name: String, kind: ItemKind = .object,
        frequency: Frequency, reminderTime: ReminderTime = .defaultTaskTime,
        initialLastCleanedAt: Date? = nil, firstDueDate: Date? = nil,
        snoozedUntil: Date? = nil, snoozedAt: Date? = nil,
        isActive: Bool = true, notificationsEnabled: Bool = true, priority: TaskPriority = .normal,
        assignmentMode: AssignmentMode = .everyone, designatedMember: UUID? = nil,
        rotationOrder: [UUID] = [], rotationExcluded: Set<UUID> = [],
        manualNextMember: UUID? = nil, manualNextSetAt: Date? = nil
    ) {
        self.id = id
        self.roomID = roomID
        self.name = name
        self.kind = kind
        self.frequency = frequency
        self.reminderTime = reminderTime
        self.initialLastCleanedAt = initialLastCleanedAt
        self.firstDueDate = firstDueDate
        self.snoozedUntil = snoozedUntil
        self.snoozedAt = snoozedAt
        self.isActive = isActive
        self.notificationsEnabled = notificationsEnabled
        self.priority = priority
        self.assignmentMode = assignmentMode
        self.designatedMember = designatedMember
        self.rotationOrder = rotationOrder
        self.rotationExcluded = rotationExcluded
        self.manualNextMember = manualNextMember
        self.manualNextSetAt = manualNextSetAt
    }
}

/// Contexte d'évaluation commun à tous les éléments d'un foyer.
public struct EvaluationContext: Sendable {
    public var now: Date
    public var isFamilyMode: Bool
    public var activeMembers: Set<UUID>
    public var engine: CleaningScheduleEngine

    public init(now: Date, isFamilyMode: Bool, activeMembers: Set<UUID>, engine: CleaningScheduleEngine) {
        self.now = now
        self.isFamilyMode = isFamilyMode
        self.activeMembers = activeMembers
        self.engine = engine
    }
}

/// État complet d'un élément, calculé à partir de sa définition et de son historique.
public struct TaskEvaluation: Hashable, Sendable {
    public var taskID: UUID
    public var schedule: ScheduleState
    public var status: TaskStatus
    public var responsibility: Responsibility
    public var latestLog: CleaningLogRecord?
    public var cleaningCount: Int
    public var cleanedToday: Bool
}

public enum TaskEvaluator {
    /// Évalue un élément. `logs` peut contenir l'historique de tout le
    /// foyer : seules les entrées de l'élément sont prises en compte.
    public static func evaluate(_ task: TaskDefinition, logs: [CleaningLogRecord], context: EvaluationContext) -> TaskEvaluation {
        let own = logs.filter { $0.taskID == task.id }
        let latest = own.max(by: Self.isOlder)

        let input = ScheduleInput(
            frequency: task.frequency,
            reminderTime: task.reminderTime,
            initialLastCleanedAt: task.initialLastCleanedAt,
            firstDueDate: task.firstDueDate,
            latestCleaningAt: latest?.cleanedAt,
            snoozedUntil: task.snoozedUntil,
            snoozedAt: task.snoozedAt,
            isActive: task.isActive
        )
        let schedule = context.engine.state(for: input)
        let status = context.engine.status(for: schedule, isActive: task.isActive, now: context.now)

        // Le prochain responsable désigné à la main n'est valable que pour
        // le cycle en cours : un nettoyage validé après l'annule.
        var manualNext: UUID?
        if let candidate = task.manualNextMember {
            let setAt = task.manualNextSetAt ?? .distantPast
            if latest == nil || setAt > (latest?.recordedAt ?? .distantPast) {
                manualNext = candidate
            }
        }
        let rotation = RotationConfiguration(
            order: task.rotationOrder,
            excluded: task.rotationExcluded,
            lastResponsible: latest.flatMap { $0.responsible ?? $0.performedBy },
            manualNext: manualNext
        )
        let responsibility = FamilyRotationEngine.responsibility(
            isFamilyMode: context.isFamilyMode,
            mode: task.assignmentMode,
            designatedMember: task.designatedMember,
            rotation: rotation,
            activeMembers: context.activeMembers
        )

        let calendar = context.engine.calendar
        let cleanedToday = own.contains { calendar.isDate($0.cleanedAt, inSameDayAs: context.now) }

        return TaskEvaluation(
            taskID: task.id,
            schedule: schedule,
            status: status,
            responsibility: responsibility,
            latestLog: latest,
            cleaningCount: own.count,
            cleanedToday: cleanedToday
        )
    }

    /// Ordre total et déterministe des nettoyages (date réelle, puis date de
    /// saisie, puis identifiant) : deux appareils choisissent toujours le
    /// même « dernier nettoyage ».
    public static func isOlder(_ lhs: CleaningLogRecord, _ rhs: CleaningLogRecord) -> Bool {
        if lhs.cleanedAt != rhs.cleanedAt { return lhs.cleanedAt < rhs.cleanedAt }
        if lhs.recordedAt != rhs.recordedAt { return lhs.recordedAt < rhs.recordedAt }
        return lhs.id.uuidString < rhs.id.uuidString
    }

    /// Tri d'affichage : urgence, puis priorité, puis échéance.
    public static func displayOrder(
        _ lhs: (definition: TaskDefinition, evaluation: TaskEvaluation),
        _ rhs: (definition: TaskDefinition, evaluation: TaskEvaluation)
    ) -> Bool {
        if lhs.evaluation.status.urgencyRank != rhs.evaluation.status.urgencyRank {
            return lhs.evaluation.status.urgencyRank < rhs.evaluation.status.urgencyRank
        }
        if lhs.definition.priority != rhs.definition.priority {
            return lhs.definition.priority > rhs.definition.priority
        }
        let l = lhs.evaluation.schedule.effectiveDueDate ?? .distantFuture
        let r = rhs.evaluation.schedule.effectiveDueDate ?? .distantFuture
        if l != r { return l < r }
        return lhs.definition.name.localizedStandardCompare(rhs.definition.name) == .orderedAscending
    }
}
