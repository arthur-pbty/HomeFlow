import Foundation
import HomeFlowCore

/// Vue immuable et calculée d'un foyer, reconstruite après chaque
/// modification. Les écrans lisent uniquement ces valeurs.
struct HomeSnapshot {
    struct HouseholdInfo: Hashable {
        var id: UUID
        var name: String
        var mode: HouseholdMode
        var syncScope: SyncScope
        var defaultReminderTime: ReminderTime
    }

    struct RoomInfo: Identifiable, Hashable {
        var id: UUID
        var name: String
        var symbol: String
        var color: PaletteColor
        var sortOrder: Int
        var notificationsEnabled: Bool
        var templateID: String?
        var itemIDs: [UUID]
        var overdueCount: Int
        var dueTodayCount: Int
        var soonCount: Int
        var activeCount: Int

        /// État dominant de la pièce, pour sa couleur d'état.
        var dominantStatus: TaskStatus {
            if overdueCount > 0 { return .overdue }
            if dueTodayCount > 0 { return .dueToday }
            if soonCount > 0 { return .soon }
            return activeCount == 0 ? .noDueDate : .upToDate
        }
    }

    struct ItemInfo: Identifiable, Hashable {
        var definition: TaskDefinition
        var evaluation: TaskEvaluation
        var symbol: String
        var notes: String
        var estimatedMinutes: Int?
        var roomName: String
        var roomSymbol: String
        var roomColor: PaletteColor
        var roomNotificationsEnabled: Bool
        var responsibleName: String?

        var id: UUID { definition.id }
        var name: String { definition.name }
        var status: TaskStatus { evaluation.status }
        var dueDate: Date? { evaluation.schedule.effectiveDueDate }
    }

    struct MemberInfo: Identifiable, Hashable {
        var id: UUID
        var name: String
        var color: PaletteColor
        var avatarSymbol: String?
        var isActive: Bool
        var role: MemberRole
        var sortOrder: Int

        var initials: String { HomeFlowCore.initials(of: name) }
    }

    var household: HouseholdInfo
    var rooms: [RoomInfo]
    var items: [UUID: ItemInfo]
    /// Tous les éléments, triés par urgence.
    var orderedItems: [ItemInfo]
    var members: [MemberInfo]
    /// Historique complet, du plus récent au plus ancien.
    var logs: [CleaningLogRecord]
    var deviceMemberID: UUID?
    var canManage: Bool
    var generatedAt: Date

    var isFamily: Bool { household.mode == .family }

    func room(_ id: UUID) -> RoomInfo? { rooms.first { $0.id == id } }
    func member(_ id: UUID?) -> MemberInfo? {
        guard let id else { return nil }
        return members.first { $0.id == id }
    }

    var activeMembers: [MemberInfo] { members.filter(\.isActive) }
    var deviceMember: MemberInfo? { member(deviceMemberID) }

    func items(in roomID: UUID) -> [ItemInfo] {
        orderedItems.filter { $0.definition.roomID == roomID }
    }

    func logs(forItem id: UUID) -> [CleaningLogRecord] { logs.filter { $0.taskID == id } }
    func logs(forRoom id: UUID) -> [CleaningLogRecord] { logs.filter { $0.roomID == id } }
    func logs(forMember id: UUID) -> [CleaningLogRecord] { logs.filter { $0.performedBy == id } }

    var overdue: [ItemInfo] { orderedItems.filter { $0.status == .overdue } }
    var dueToday: [ItemInfo] { orderedItems.filter { $0.status == .dueToday } }
    var snoozed: [ItemInfo] { orderedItems.filter { $0.status == .snoozed } }

    /// Éléments à venir dans les `days` prochains jours (hors aujourd'hui).
    func upcoming(days: Int = 7, calendar: Calendar = .current) -> [ItemInfo] {
        let limit = calendar.date(byAdding: .day, value: days + 1, to: calendar.startOfDay(for: generatedAt)) ?? generatedAt
        return orderedItems
            .filter { ($0.status == .soon || $0.status == .upToDate || $0.status == .snoozed) && ($0.dueDate ?? .distantFuture) < limit }
            .sorted { ($0.dueDate ?? .distantFuture) < ($1.dueDate ?? .distantFuture) }
    }

    var doneToday: [ItemInfo] { orderedItems.filter(\.evaluation.cleanedToday) }

    var progress: (done: Int, remaining: Int, ratio: Double) {
        StatisticsCalculator.dailyProgress(tasks: orderedItems.map(\.evaluation))
    }

    /// Le membre courant est-il responsable de cet élément (ou est-ce une tâche commune) ?
    func isMine(_ item: ItemInfo) -> Bool {
        guard isFamily, let me = deviceMemberID else { return true }
        switch item.evaluation.responsibility {
        case .member(let id): return id == me
        case .everyone, .unassigned: return true
        }
    }
}
