import Foundation
import HomeFlowCore
import SwiftData

// Les entités sont reliées par identifiants (UUID) plutôt que par des
// relations SwiftData : chaque enregistrement se synchronise
// indépendamment avec CloudKit, dans n'importe quel ordre, et une entrée
// d'historique reste lisible même si sa pièce a été supprimée.
//
// Chaque entité porte :
// - `modifiedAt` / `modifiedBy` : résolution déterministe des conflits ;
// - `systemFields` : champs système CloudKit (étiquette de version) archivés.

/// Mode d'utilisation d'un foyer.
enum HouseholdMode: String, Codable, CaseIterable, Identifiable {
    case solo
    case family

    var id: String { rawValue }

    var label: String {
        switch self {
        case .solo: "Individuel"
        case .family: "Famille"
        }
    }
}

/// Emplacement de synchronisation d'un foyer.
enum SyncScope: String, Codable {
    /// Données uniquement sur cet appareil.
    case local
    /// Foyer créé ici et synchronisé dans la base iCloud privée (propriétaire).
    case privateCloud
    /// Foyer rejoint via une invitation (base iCloud partagée).
    case sharedCloud
}

/// Rôle d'un membre dans le foyer.
enum MemberRole: String, Codable, CaseIterable, Identifiable {
    case admin
    case member

    var id: String { rawValue }

    var label: String {
        switch self {
        case .admin: "Administrateur"
        case .member: "Membre"
        }
    }
}

@Model
final class Household {
    var id: UUID = UUID()
    var name: String = ""
    var modeRaw: String = HouseholdMode.solo.rawValue
    var defaultReminderHour: Int = 9
    var defaultReminderMinute: Int = 0
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    var modifiedBy: String = ""
    var syncScopeRaw: String = SyncScope.local.rawValue
    /// Propriétaire de la zone CloudKit (foyers rejoints).
    var zoneOwnerName: String?
    var systemFields: Data?

    init(id: UUID = UUID(), name: String, mode: HouseholdMode) {
        self.id = id
        self.name = name
        self.modeRaw = mode.rawValue
    }

    var mode: HouseholdMode {
        get { HouseholdMode(rawValue: modeRaw) ?? .solo }
        set { modeRaw = newValue.rawValue }
    }

    var syncScope: SyncScope {
        get { SyncScope(rawValue: syncScopeRaw) ?? .local }
        set { syncScopeRaw = newValue.rawValue }
    }

    var defaultReminderTime: ReminderTime {
        get { ReminderTime(hour: defaultReminderHour, minute: defaultReminderMinute) }
        set {
            defaultReminderHour = newValue.hour
            defaultReminderMinute = newValue.minute
        }
    }
}

@Model
final class Room {
    var id: UUID = UUID()
    var householdID: UUID = UUID()
    var name: String = ""
    var symbol: String = "house"
    var colorRaw: String = PaletteColor.sage.rawValue
    var sortOrder: Int = 0
    var notificationsEnabled: Bool = true
    var templateID: String?
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    var modifiedBy: String = ""
    var systemFields: Data?

    init(id: UUID = UUID(), householdID: UUID, name: String, symbol: String, color: PaletteColor, sortOrder: Int, templateID: String? = nil) {
        self.id = id
        self.householdID = householdID
        self.name = name
        self.symbol = symbol
        self.colorRaw = color.rawValue
        self.sortOrder = sortOrder
        self.templateID = templateID
    }

    var color: PaletteColor {
        get { PaletteColor(rawValue: colorRaw) ?? .sage }
        set { colorRaw = newValue.rawValue }
    }
}

@Model
final class CleaningItem {
    var id: UUID = UUID()
    var householdID: UUID = UUID()
    var roomID: UUID = UUID()
    var name: String = ""
    var symbol: String = "sparkles"
    var kindRaw: String = ItemKind.object.rawValue
    var notes: String = ""
    var estimatedMinutes: Int?
    var priorityRaw: Int = TaskPriority.normal.rawValue
    var frequencyValue: Int = 7
    var frequencyUnitRaw: String = FrequencyUnit.day.rawValue
    var reminderHour: Int = 9
    var reminderMinute: Int = 0
    var initialLastCleanedAt: Date?
    var firstDueDate: Date?
    var snoozedUntil: Date?
    var snoozedAt: Date?
    var isActive: Bool = true
    var notificationsEnabled: Bool = true
    var assignmentModeRaw: String = AssignmentMode.everyone.rawValue
    var designatedMemberID: UUID?
    /// Ordre de rotation : UUID séparés par des virgules.
    var rotationOrderRaw: String = ""
    var rotationExcludedRaw: String = ""
    var manualNextMemberID: UUID?
    var manualNextSetAt: Date?
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    var modifiedBy: String = ""
    var systemFields: Data?

    init(id: UUID = UUID(), householdID: UUID, roomID: UUID, name: String) {
        self.id = id
        self.householdID = householdID
        self.roomID = roomID
        self.name = name
    }

    var kind: ItemKind {
        get { ItemKind(rawValue: kindRaw) ?? .object }
        set { kindRaw = newValue.rawValue }
    }

    var priority: TaskPriority {
        get { TaskPriority(rawValue: priorityRaw) ?? .normal }
        set { priorityRaw = newValue.rawValue }
    }

    var frequency: Frequency {
        get { Frequency(value: frequencyValue, unit: FrequencyUnit(rawValue: frequencyUnitRaw) ?? .day) }
        set {
            frequencyValue = newValue.value
            frequencyUnitRaw = newValue.unit.rawValue
        }
    }

    var reminderTime: ReminderTime {
        get { ReminderTime(hour: reminderHour, minute: reminderMinute) }
        set {
            reminderHour = newValue.hour
            reminderMinute = newValue.minute
        }
    }

    var assignmentMode: AssignmentMode {
        get { AssignmentMode(rawValue: assignmentModeRaw) ?? .everyone }
        set { assignmentModeRaw = newValue.rawValue }
    }

    var rotationOrder: [UUID] {
        get { UUIDList.decode(rotationOrderRaw) }
        set { rotationOrderRaw = UUIDList.encode(newValue) }
    }

    var rotationExcluded: Set<UUID> {
        get { Set(UUIDList.decode(rotationExcludedRaw)) }
        set { rotationExcludedRaw = UUIDList.encode(newValue.sorted { $0.uuidString < $1.uuidString }) }
    }

    /// Valeur indépendante du stockage, utilisée par le moteur métier.
    var definition: TaskDefinition {
        TaskDefinition(
            id: id, roomID: roomID, name: name, kind: kind, frequency: frequency, reminderTime: reminderTime,
            initialLastCleanedAt: initialLastCleanedAt, firstDueDate: firstDueDate,
            snoozedUntil: snoozedUntil, snoozedAt: snoozedAt,
            isActive: isActive, notificationsEnabled: notificationsEnabled, priority: priority,
            assignmentMode: assignmentMode, designatedMember: designatedMemberID,
            rotationOrder: rotationOrder, rotationExcluded: rotationExcluded,
            manualNextMember: manualNextMemberID, manualNextSetAt: manualNextSetAt
        )
    }
}

@Model
final class CleaningLog {
    var id: UUID = UUID()
    var householdID: UUID = UUID()
    var taskID: UUID = UUID()
    var roomID: UUID = UUID()
    var taskName: String = ""
    var roomName: String = ""
    var cleanedAt: Date = Date()
    var recordedAt: Date = Date()
    var performedByID: UUID?
    var responsibleID: UUID?
    var dueAt: Date?
    var note: String = ""
    var modifiedAt: Date = Date()
    var modifiedBy: String = ""
    var systemFields: Data?

    init(id: UUID = UUID(), householdID: UUID, record: CleaningLogRecord) {
        self.id = id
        self.householdID = householdID
        apply(record)
    }

    func apply(_ record: CleaningLogRecord) {
        taskID = record.taskID
        roomID = record.roomID
        taskName = record.taskName
        roomName = record.roomName
        cleanedAt = record.cleanedAt
        recordedAt = record.recordedAt
        performedByID = record.performedBy
        responsibleID = record.responsible
        dueAt = record.dueAt
        note = record.note
    }

    var record: CleaningLogRecord {
        CleaningLogRecord(
            id: id, taskID: taskID, roomID: roomID, taskName: taskName, roomName: roomName,
            cleanedAt: cleanedAt, recordedAt: recordedAt, performedBy: performedByID,
            responsible: responsibleID, dueAt: dueAt, note: note
        )
    }
}

@Model
final class Member {
    var id: UUID = UUID()
    var householdID: UUID = UUID()
    var displayName: String = ""
    var colorRaw: String = PaletteColor.ocean.rawValue
    /// Symbole d'avatar ; `nil` = initiales.
    var avatarSymbol: String?
    var isActive: Bool = true
    var roleRaw: String = MemberRole.member.rawValue
    var sortOrder: Int = 0
    var createdAt: Date = Date()
    var modifiedAt: Date = Date()
    var modifiedBy: String = ""
    var systemFields: Data?

    init(id: UUID = UUID(), householdID: UUID, displayName: String, color: PaletteColor, role: MemberRole, sortOrder: Int) {
        self.id = id
        self.householdID = householdID
        self.displayName = displayName
        self.colorRaw = color.rawValue
        self.roleRaw = role.rawValue
        self.sortOrder = sortOrder
    }

    var color: PaletteColor {
        get { PaletteColor(rawValue: colorRaw) ?? .ocean }
        set { colorRaw = newValue.rawValue }
    }

    var role: MemberRole {
        get { MemberRole(rawValue: roleRaw) ?? .member }
        set { roleRaw = newValue.rawValue }
    }
}

/// Encodage compact d'une liste d'UUID.
enum UUIDList {
    static func encode(_ ids: [UUID]) -> String {
        ids.map(\.uuidString).joined(separator: ",")
    }

    static func decode(_ raw: String) -> [UUID] {
        raw.split(separator: ",").compactMap { UUID(uuidString: String($0)) }
    }
}

enum HomeFlowSchema {
    static let models: [any PersistentModel.Type] = [Household.self, Room.self, CleaningItem.self, CleaningLog.self, Member.self]
}
