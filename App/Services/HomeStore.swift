import Foundation
import HomeFlowCore
import Observation
import SwiftData

/// Type d'enregistrement synchronisé.
enum RecordKind: String, CaseIterable, Sendable {
    case household = "Household"
    case room = "Room"
    case item = "CleaningItem"
    case log = "CleaningLog"
    case member = "Member"
}

/// Référence vers un enregistrement modifié ou supprimé.
struct RecordRef: Hashable, Sendable {
    var kind: RecordKind
    var id: UUID
    var householdID: UUID
}

/// Réponse à « Quand cet élément a-t-il été nettoyé pour la dernière fois ? ».
enum LastCleanedAnswer: Hashable {
    case today
    case yesterday
    case date(Date)
    case firstDue(Date)

    var label: String {
        switch self {
        case .today: "Aujourd'hui"
        case .yesterday: "Hier"
        case .date: "Choisir une date"
        case .firstDue: "Définir la première échéance"
        }
    }
}

/// Brouillon d'élément utilisé par les formulaires.
struct ItemDraft: Hashable {
    var roomID: UUID
    var name: String = ""
    var symbol: String = "sparkles"
    var kind: ItemKind = .object
    var notes: String = ""
    var estimatedMinutes: Int?
    var priority: TaskPriority = .normal
    var frequency: Frequency = .days(7)
    var reminderTime: ReminderTime = .defaultTaskTime
    var lastCleaned: LastCleanedAnswer?
    var notificationsEnabled: Bool = true
    var isActive: Bool = true
    var assignmentMode: AssignmentMode = .everyone
    var designatedMemberID: UUID?
    var rotationOrder: [UUID] = []
    var rotationExcluded: Set<UUID> = []

    var isValid: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// Erreur présentée à l'utilisateur.
struct UserFacingError: Identifiable {
    let id = UUID()
    var title: String
    var message: String
}

/// Façade unique de lecture et d'écriture des données d'un foyer.
///
/// Toute modification passe par ici et suit le même chemin :
/// enregistrement SwiftData → recalcul de l'instantané → reprogrammation
/// des notifications → mise à jour du widget → envoi à la synchronisation.
@MainActor
@Observable
final class HomeStore {
    let context: ModelContext
    let preferences: DevicePreferences
    let calendarProvider: () -> Calendar
    let clock: () -> Date

    /// Branchements optionnels (absents dans les tests).
    var onSnapshotChanged: ((HomeSnapshot?) -> Void)?
    var onRecordsChanged: ((_ saved: [RecordRef], _ deleted: [RecordRef]) -> Void)?

    private(set) var households: [HouseholdSummary] = []
    private(set) var snapshot: HomeSnapshot?
    var lastError: UserFacingError?
    let isUsingFallbackStore: Bool

    struct HouseholdSummary: Identifiable, Hashable {
        var id: UUID
        var name: String
        var mode: HouseholdMode
        var syncScope: SyncScope
    }

    init(
        context: ModelContext,
        preferences: DevicePreferences,
        isUsingFallbackStore: Bool = false,
        calendar: @escaping () -> Calendar = { .current },
        clock: @escaping () -> Date = { Date() }
    ) {
        self.context = context
        self.preferences = preferences
        self.isUsingFallbackStore = isUsingFallbackStore
        self.calendarProvider = calendar
        self.clock = clock
        reload()
    }

    var calendar: Calendar { calendarProvider() }
    var engine: CleaningScheduleEngine { CleaningScheduleEngine(calendar: calendar) }
    var activeHouseholdID: UUID? { snapshot?.household.id }

    // MARK: - Lecture

    /// Reconstruit l'instantané du foyer actif à partir de la base.
    func reload() {
        let all = (try? context.fetch(FetchDescriptor<Household>(sortBy: [SortDescriptor(\.createdAt)]))) ?? []
        households = all.map { HouseholdSummary(id: $0.id, name: $0.name, mode: $0.mode, syncScope: $0.syncScope) }

        let household = all.first { $0.id == preferences.activeHouseholdID } ?? all.first
        if let household, preferences.activeHouseholdID != household.id {
            preferences.activeHouseholdID = household.id
        }
        guard let household else {
            snapshot = nil
            onSnapshotChanged?(nil)
            return
        }
        snapshot = buildSnapshot(for: household)
        onSnapshotChanged?(snapshot)
    }

    private func buildSnapshot(for household: Household) -> HomeSnapshot {
        let hid = household.id
        let now = clock()
        let rooms = fetch(Room.self, #Predicate { $0.householdID == hid }).sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }
        let items = fetch(CleaningItem.self, #Predicate { $0.householdID == hid })
        let logs = fetch(CleaningLog.self, #Predicate { $0.householdID == hid }).map(\.record)
        let members = fetch(Member.self, #Predicate { $0.householdID == hid }).sorted { ($0.sortOrder, $0.createdAt) < ($1.sortOrder, $1.createdAt) }

        let memberInfos = members.map {
            HomeSnapshot.MemberInfo(id: $0.id, name: $0.displayName, color: $0.color, avatarSymbol: $0.avatarSymbol, isActive: $0.isActive, role: $0.role, sortOrder: $0.sortOrder)
        }
        let memberNames = Dictionary(memberInfos.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let evaluationContext = EvaluationContext(
            now: now,
            isFamilyMode: household.mode == .family,
            activeMembers: Set(memberInfos.filter(\.isActive).map(\.id)),
            engine: engine
        )
        let logsByTask = Dictionary(grouping: logs, by: \.taskID)
        let roomsByID = Dictionary(rooms.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        var itemInfos: [UUID: HomeSnapshot.ItemInfo] = [:]
        for item in items {
            let definition = item.definition
            let evaluation = TaskEvaluator.evaluate(definition, logs: logsByTask[item.id] ?? [], context: evaluationContext)
            let room = roomsByID[item.roomID]
            itemInfos[item.id] = HomeSnapshot.ItemInfo(
                definition: definition,
                evaluation: evaluation,
                symbol: item.symbol,
                notes: item.notes,
                estimatedMinutes: item.estimatedMinutes,
                roomName: room?.name ?? "Pièce supprimée",
                roomSymbol: room?.symbol ?? "questionmark.square.dashed",
                roomColor: room?.color ?? .slate,
                roomNotificationsEnabled: room?.notificationsEnabled ?? false,
                responsibleName: evaluation.responsibility.memberID.flatMap { memberNames[$0] }
            )
        }
        let ordered = itemInfos.values.sorted { lhs, rhs in
            TaskEvaluator.displayOrder((lhs.definition, lhs.evaluation), (rhs.definition, rhs.evaluation))
        }

        let roomInfos = rooms.map { room -> HomeSnapshot.RoomInfo in
            let own = ordered.filter { $0.definition.roomID == room.id }
            return HomeSnapshot.RoomInfo(
                id: room.id, name: room.name, symbol: room.symbol, color: room.color, sortOrder: room.sortOrder,
                notificationsEnabled: room.notificationsEnabled, templateID: room.templateID,
                itemIDs: own.map(\.id),
                overdueCount: own.filter { $0.status == .overdue }.count,
                dueTodayCount: own.filter { $0.status == .dueToday }.count,
                soonCount: own.filter { $0.status == .soon }.count,
                activeCount: own.filter { $0.status != .disabled }.count
            )
        }

        let deviceMember = preferences.deviceMember(for: hid).flatMap { id in memberInfos.contains { $0.id == id } ? id : nil }
        return HomeSnapshot(
            household: .init(id: hid, name: household.name, mode: household.mode, syncScope: household.syncScope, defaultReminderTime: household.defaultReminderTime),
            rooms: roomInfos,
            items: itemInfos,
            orderedItems: ordered,
            members: memberInfos,
            logs: logs.sorted { TaskEvaluator.isOlder($1, $0) },
            deviceMemberID: deviceMember,
            canManage: Self.canManage(household: household, deviceMember: memberInfos.first { $0.id == deviceMember }),
            generatedAt: now
        )
    }

    /// Droits d'administration : toujours en mode individuel et sur
    /// l'appareil propriétaire ; pour un foyer rejoint, seulement si le
    /// profil associé à l'appareil est administrateur.
    static func canManage(household: Household, deviceMember: HomeSnapshot.MemberInfo?) -> Bool {
        if household.mode == .solo { return true }
        if household.syncScope != .sharedCloud { return true }
        return deviceMember?.role == .admin
    }

    private func fetch<T: PersistentModel>(_ type: T.Type, _ predicate: Predicate<T>) -> [T] {
        (try? context.fetch(FetchDescriptor<T>(predicate: predicate))) ?? []
    }

    func model<T: PersistentModel>(_ type: T.Type, id: UUID) -> T? where T: IdentifiedModel {
        var descriptor = FetchDescriptor<T>(predicate: T.predicate(id: id))
        descriptor.fetchLimit = 1
        return try? context.fetch(descriptor).first
    }

    // MARK: - Enregistrement

    private func touch(_ object: some SyncedModel) {
        object.modifiedAt = clock()
        object.modifiedBy = preferences.deviceID
    }

    /// Enregistre, recalcule et propage les changements.
    @discardableResult
    func commit(saved: [RecordRef] = [], deleted: [RecordRef] = []) -> Bool {
        do {
            if context.hasChanges { try context.save() }
        } catch {
            context.rollback()
            lastError = UserFacingError(title: "Enregistrement impossible", message: "Vos dernières modifications n'ont pas pu être enregistrées. (\(error.localizedDescription))")
            reload()
            return false
        }
        reload()
        if !saved.isEmpty || !deleted.isEmpty {
            onRecordsChanged?(saved, deleted)
        }
        return true
    }

    // MARK: - Foyers

    @discardableResult
    func createHousehold(name: String, mode: HouseholdMode, ownerName: String?, additionalMembers: [String] = []) -> UUID {
        let household = Household(name: name.trimmed.isEmpty ? "Ma maison" : name.trimmed, mode: mode)
        touch(household)
        context.insert(household)
        var saved = [RecordRef(kind: .household, id: household.id, householdID: household.id)]

        let names = ([ownerName ?? ""] + additionalMembers).map(\.trimmed).filter { !$0.isEmpty }
        if mode == .family || !names.isEmpty {
            let colors = PaletteColor.allCases
            for (index, memberName) in names.enumerated() {
                let member = Member(householdID: household.id, displayName: memberName, color: colors[(index * 3 + 1) % colors.count], role: index == 0 ? .admin : .member, sortOrder: index)
                touch(member)
                context.insert(member)
                saved.append(RecordRef(kind: .member, id: member.id, householdID: household.id))
                if index == 0 { preferences.setDeviceMember(member.id, for: household.id) }
            }
        }
        if let ownerName, !ownerName.trimmed.isEmpty { preferences.userFirstName = ownerName.trimmed }
        preferences.activeHouseholdID = household.id
        commit(saved: saved)
        return household.id
    }

    func switchHousehold(to id: UUID) {
        preferences.activeHouseholdID = id
        reload()
    }

    func updateHousehold(name: String? = nil, mode: HouseholdMode? = nil, defaultReminderTime: ReminderTime? = nil) {
        guard let id = activeHouseholdID, let household = model(Household.self, id: id) else { return }
        if let name, !name.trimmed.isEmpty { household.name = name.trimmed }
        if let mode { household.mode = mode }
        if let defaultReminderTime { household.defaultReminderTime = defaultReminderTime }
        touch(household)
        commit(saved: [RecordRef(kind: .household, id: id, householdID: id)])
    }

    /// Supprime un foyer et toutes ses données de cet appareil.
    /// `propagate` = supprimer aussi dans iCloud (propriétaire).
    func deleteHousehold(_ id: UUID, propagate: Bool = true) {
        var deleted: [RecordRef] = []
        for item in fetch(CleaningItem.self, #Predicate { $0.householdID == id }) { context.delete(item) }
        for log in fetch(CleaningLog.self, #Predicate { $0.householdID == id }) { context.delete(log) }
        for room in fetch(Room.self, #Predicate { $0.householdID == id }) { context.delete(room) }
        for member in fetch(Member.self, #Predicate { $0.householdID == id }) { context.delete(member) }
        if let household = model(Household.self, id: id) {
            context.delete(household)
            if propagate { deleted.append(RecordRef(kind: .household, id: id, householdID: id)) }
        }
        preferences.setDeviceMember(nil, for: id)
        if preferences.activeHouseholdID == id { preferences.activeHouseholdID = nil }
        commit(deleted: deleted)
    }

    // MARK: - Pièces

    @discardableResult
    func addRoom(name: String, symbol: String, color: PaletteColor, templateID: String? = nil) -> UUID? {
        guard let hid = activeHouseholdID else { return nil }
        let order = (snapshot?.rooms.map(\.sortOrder).max() ?? -1) + 1
        let room = Room(householdID: hid, name: name.trimmed.isEmpty ? "Nouvelle pièce" : name.trimmed, symbol: symbol, color: color, sortOrder: order, templateID: templateID)
        touch(room)
        context.insert(room)
        commit(saved: [RecordRef(kind: .room, id: room.id, householdID: hid)])
        return room.id
    }

    /// Ajoute une pièce et, en une fois, les éléments sélectionnés.
    @discardableResult
    func addRoom(from template: RoomTemplate?, name: String, symbol: String, color: PaletteColor, items drafts: [ItemDraft]) -> UUID? {
        guard let roomID = addRoom(name: name, symbol: symbol, color: color, templateID: template?.id) else { return nil }
        addItems(drafts.map { var d = $0; d.roomID = roomID; return d })
        return roomID
    }

    func updateRoom(_ id: UUID, name: String, symbol: String, color: PaletteColor, notificationsEnabled: Bool) {
        guard let room = model(Room.self, id: id) else { return }
        room.name = name.trimmed.isEmpty ? room.name : name.trimmed
        room.symbol = symbol
        room.color = color
        room.notificationsEnabled = notificationsEnabled
        touch(room)
        commit(saved: [RecordRef(kind: .room, id: id, householdID: room.householdID)])
    }

    func reorderRooms(_ ids: [UUID]) {
        var saved: [RecordRef] = []
        for (index, id) in ids.enumerated() {
            guard let room = model(Room.self, id: id), room.sortOrder != index else { continue }
            room.sortOrder = index
            touch(room)
            saved.append(RecordRef(kind: .room, id: id, householdID: room.householdID))
        }
        commit(saved: saved)
    }

    /// Supprime une pièce et ses éléments. L'historique est conservé :
    /// il garde le nom de la pièce et de l'élément au moment du nettoyage.
    func deleteRoom(_ id: UUID) {
        guard let room = model(Room.self, id: id) else { return }
        let hid = room.householdID
        var deleted = [RecordRef(kind: .room, id: id, householdID: hid)]
        for item in fetch(CleaningItem.self, #Predicate { $0.roomID == id }) {
            deleted.append(RecordRef(kind: .item, id: item.id, householdID: hid))
            context.delete(item)
        }
        context.delete(room)
        commit(deleted: deleted)
    }

    // MARK: - Éléments

    func newDraft(roomID: UUID, kind: ItemKind = .object) -> ItemDraft {
        var draft = ItemDraft(roomID: roomID)
        draft.kind = kind
        draft.symbol = kind == .task ? "sparkles" : "circle.grid.2x2"
        draft.reminderTime = snapshot?.household.defaultReminderTime ?? .defaultTaskTime
        draft.rotationOrder = snapshot?.activeMembers.map(\.id) ?? []
        return draft
    }

    func draft(for itemID: UUID) -> ItemDraft? {
        guard let item = model(CleaningItem.self, id: itemID) else { return nil }
        return ItemDraft(
            roomID: item.roomID, name: item.name, symbol: item.symbol, kind: item.kind, notes: item.notes,
            estimatedMinutes: item.estimatedMinutes, priority: item.priority, frequency: item.frequency,
            reminderTime: item.reminderTime, lastCleaned: nil, notificationsEnabled: item.notificationsEnabled,
            isActive: item.isActive, assignmentMode: item.assignmentMode, designatedMemberID: item.designatedMemberID,
            rotationOrder: item.rotationOrder, rotationExcluded: item.rotationExcluded
        )
    }

    @discardableResult
    func addItem(_ draft: ItemDraft) -> UUID? {
        addItems([draft]).first
    }

    @discardableResult
    func addItems(_ drafts: [ItemDraft]) -> [UUID] {
        guard let hid = activeHouseholdID else { return [] }
        var saved: [RecordRef] = []
        for draft in drafts where draft.isValid {
            let item = CleaningItem(householdID: hid, roomID: draft.roomID, name: draft.name.trimmed)
            apply(draft, to: item)
            switch draft.lastCleaned {
            case .today: item.initialLastCleanedAt = clock()
            case .yesterday: item.initialLastCleanedAt = calendar.date(byAdding: .day, value: -1, to: clock())
            case .date(let date): item.initialLastCleanedAt = min(date, clock())
            case .firstDue(let date): item.firstDueDate = draft.reminderTime.applied(to: date, calendar: calendar)
            case nil: break
            }
            touch(item)
            context.insert(item)
            saved.append(RecordRef(kind: .item, id: item.id, householdID: hid))
        }
        commit(saved: saved)
        return saved.map(\.id)
    }

    func updateItem(_ id: UUID, with draft: ItemDraft) {
        guard let item = model(CleaningItem.self, id: id) else { return }
        apply(draft, to: item)
        touch(item)
        commit(saved: [RecordRef(kind: .item, id: id, householdID: item.householdID)])
    }

    private func apply(_ draft: ItemDraft, to item: CleaningItem) {
        item.roomID = draft.roomID
        item.name = draft.name.trimmed
        item.symbol = draft.symbol
        item.kind = draft.kind
        item.notes = draft.notes.trimmed
        item.estimatedMinutes = draft.estimatedMinutes.flatMap { $0 > 0 ? $0 : nil }
        item.priority = draft.priority
        item.frequency = draft.frequency
        item.reminderTime = draft.reminderTime
        item.notificationsEnabled = draft.notificationsEnabled
        item.isActive = draft.isActive
        item.assignmentMode = draft.assignmentMode
        item.designatedMemberID = draft.designatedMemberID
        item.rotationOrder = draft.rotationOrder
        item.rotationExcluded = draft.rotationExcluded
    }

    func setItemActive(_ id: UUID, _ active: Bool) {
        guard let item = model(CleaningItem.self, id: id) else { return }
        item.isActive = active
        touch(item)
        commit(saved: [RecordRef(kind: .item, id: id, householdID: item.householdID)])
    }

    func deleteItem(_ id: UUID) {
        guard let item = model(CleaningItem.self, id: id) else { return }
        let ref = RecordRef(kind: .item, id: id, householdID: item.householdID)
        context.delete(item)
        commit(deleted: [ref])
    }

    // MARK: - Nettoyages

    /// Enregistre un nettoyage réel et démarre un nouveau cycle.
    /// Retourne l'identifiant de l'entrée d'historique (pour l'annulation).
    @discardableResult
    func markCleaned(_ itemID: UUID, at date: Date? = nil, by memberID: UUID? = nil, note: String = "") -> UUID? {
        guard let item = model(CleaningItem.self, id: itemID), let info = snapshot?.items[itemID] else { return nil }
        let now = clock()
        let cleanedAt = min(date ?? now, now)
        let performer = memberID ?? snapshot?.deviceMemberID
        let record = CleaningLogRecord(
            taskID: itemID,
            roomID: item.roomID,
            taskName: item.name,
            roomName: info.roomName,
            cleanedAt: cleanedAt,
            recordedAt: now,
            performedBy: snapshot?.isFamily == true ? performer : nil,
            responsible: info.evaluation.responsibility.memberID,
            dueAt: info.evaluation.schedule.dueDate,
            note: note.trimmed
        )
        let log = CleaningLog(id: record.id, householdID: item.householdID, record: record)
        touch(log)
        context.insert(log)
        var saved = [RecordRef(kind: .log, id: log.id, householdID: item.householdID)]

        // Le report du cycle terminé n'a plus d'objet.
        if item.snoozedUntil != nil {
            item.snoozedUntil = nil
            item.snoozedAt = nil
            touch(item)
            saved.append(RecordRef(kind: .item, id: itemID, householdID: item.householdID))
        }
        commit(saved: saved)
        return log.id
    }

    /// Corrige une entrée d'historique (date, note, auteur).
    func updateLog(_ id: UUID, cleanedAt: Date, note: String, performedBy: UUID?) {
        guard let log = model(CleaningLog.self, id: id) else { return }
        log.cleanedAt = min(cleanedAt, clock())
        log.note = note.trimmed
        log.performedByID = performedBy
        touch(log)
        commit(saved: [RecordRef(kind: .log, id: id, householdID: log.householdID)])
    }

    /// Supprime une entrée (annulation d'une saisie) : l'échéance et la
    /// rotation sont recalculées à partir de l'historique restant.
    func deleteLog(_ id: UUID) {
        guard let log = model(CleaningLog.self, id: id) else { return }
        let ref = RecordRef(kind: .log, id: id, householdID: log.householdID)
        context.delete(log)
        commit(deleted: [ref])
    }

    /// Décale temporairement le rappel. Ne touche ni au dernier nettoyage,
    /// ni à la fréquence, ni à la rotation.
    func snooze(_ itemID: UUID, option: SnoozeOption) {
        guard let item = model(CleaningItem.self, id: itemID) else { return }
        let now = clock()
        item.snoozedUntil = engine.snoozeDate(for: option, now: now, reminderTime: item.reminderTime)
        item.snoozedAt = now
        touch(item)
        commit(saved: [RecordRef(kind: .item, id: itemID, householdID: item.householdID)])
    }

    func clearSnooze(_ itemID: UUID) {
        guard let item = model(CleaningItem.self, id: itemID) else { return }
        item.snoozedUntil = nil
        item.snoozedAt = nil
        touch(item)
        commit(saved: [RecordRef(kind: .item, id: itemID, householdID: item.householdID)])
    }

    // MARK: - Famille

    @discardableResult
    func addMember(name: String, color: PaletteColor, avatarSymbol: String?, role: MemberRole = .member) -> UUID? {
        guard let hid = activeHouseholdID else { return nil }
        let order = (snapshot?.members.map(\.sortOrder).max() ?? -1) + 1
        let member = Member(householdID: hid, displayName: name.trimmed, color: color, role: role, sortOrder: order)
        member.avatarSymbol = avatarSymbol
        touch(member)
        context.insert(member)
        var saved = [RecordRef(kind: .member, id: member.id, householdID: hid)]

        // Le nouveau membre rejoint la fin des rotations existantes.
        for item in fetch(CleaningItem.self, #Predicate { $0.householdID == hid }) where item.assignmentMode == .rotation {
            item.rotationOrder = item.rotationOrder + [member.id]
            touch(item)
            saved.append(RecordRef(kind: .item, id: item.id, householdID: hid))
        }
        commit(saved: saved)
        return member.id
    }

    func updateMember(_ id: UUID, name: String, color: PaletteColor, avatarSymbol: String?, role: MemberRole, isActive: Bool) {
        guard let member = model(Member.self, id: id) else { return }
        if !name.trimmed.isEmpty { member.displayName = name.trimmed }
        member.color = color
        member.avatarSymbol = avatarSymbol
        member.role = role
        member.isActive = isActive
        touch(member)
        commit(saved: [RecordRef(kind: .member, id: id, householdID: member.householdID)])
    }

    func setMemberActive(_ id: UUID, _ active: Bool) {
        guard let member = model(Member.self, id: id) else { return }
        member.isActive = active
        touch(member)
        commit(saved: [RecordRef(kind: .member, id: id, householdID: member.householdID)])
    }

    func reorderMembers(_ ids: [UUID]) {
        var saved: [RecordRef] = []
        for (index, id) in ids.enumerated() {
            guard let member = model(Member.self, id: id), member.sortOrder != index else { continue }
            member.sortOrder = index
            touch(member)
            saved.append(RecordRef(kind: .member, id: id, householdID: member.householdID))
        }
        commit(saved: saved)
    }

    /// Supprime un membre : il quitte les rotations, ses attributions
    /// deviennent communes. Son historique reste lisible (« Ancien membre »).
    func deleteMember(_ id: UUID) {
        guard let member = model(Member.self, id: id) else { return }
        let hid = member.householdID
        var saved: [RecordRef] = []
        for item in fetch(CleaningItem.self, #Predicate { $0.householdID == hid }) {
            var changed = false
            if item.designatedMemberID == id {
                item.designatedMemberID = nil
                item.assignmentMode = .everyone
                changed = true
            }
            if item.rotationOrder.contains(id) {
                item.rotationOrder = item.rotationOrder.filter { $0 != id }
                item.rotationExcluded = item.rotationExcluded.subtracting([id])
                changed = true
            }
            if item.manualNextMemberID == id {
                item.manualNextMemberID = nil
                changed = true
            }
            if changed {
                touch(item)
                saved.append(RecordRef(kind: .item, id: item.id, householdID: hid))
            }
        }
        if preferences.deviceMember(for: hid) == id { preferences.setDeviceMember(nil, for: hid) }
        context.delete(member)
        commit(saved: saved, deleted: [RecordRef(kind: .member, id: id, householdID: hid)])
    }

    func setDeviceMember(_ id: UUID?) {
        guard let hid = activeHouseholdID else { return }
        preferences.setDeviceMember(id, for: hid)
        reload()
    }

    func setAssignment(_ itemID: UUID, mode: AssignmentMode, designated: UUID? = nil) {
        guard let item = model(CleaningItem.self, id: itemID) else { return }
        item.assignmentMode = mode
        item.designatedMemberID = mode == .designated ? designated : item.designatedMemberID
        if mode == .rotation, item.rotationOrder.isEmpty {
            item.rotationOrder = snapshot?.activeMembers.map(\.id) ?? []
        }
        touch(item)
        commit(saved: [RecordRef(kind: .item, id: itemID, householdID: item.householdID)])
    }

    func setRotation(_ itemID: UUID, order: [UUID], excluded: Set<UUID>) {
        guard let item = model(CleaningItem.self, id: itemID) else { return }
        item.rotationOrder = order
        item.rotationExcluded = excluded
        touch(item)
        commit(saved: [RecordRef(kind: .item, id: itemID, householdID: item.householdID)])
    }

    /// Désigne manuellement le prochain responsable (cycle en cours).
    func setNextResponsible(_ itemID: UUID, member: UUID?) {
        guard let item = model(CleaningItem.self, id: itemID) else { return }
        item.manualNextMemberID = member
        item.manualNextSetAt = member == nil ? nil : clock()
        touch(item)
        commit(saved: [RecordRef(kind: .item, id: itemID, householdID: item.householdID)])
    }

    // MARK: - Export

    func exportData() throws -> Data {
        guard let snapshot else { throw CocoaError(.fileNoSuchFile) }
        let export = HouseholdExport(
            exportedAt: clock(),
            householdName: snapshot.household.name,
            mode: snapshot.household.mode.rawValue,
            rooms: snapshot.rooms.map { .init(id: $0.id, name: $0.name, systemImage: $0.symbol, color: $0.color.rawValue, sortOrder: $0.sortOrder) },
            items: snapshot.orderedItems.map {
                .init(
                    id: $0.id, roomID: $0.definition.roomID, name: $0.name, kind: $0.definition.kind.rawValue,
                    frequencyValue: $0.definition.frequency.value, frequencyUnit: $0.definition.frequency.unit.rawValue,
                    reminderHour: $0.definition.reminderTime.hour, reminderMinute: $0.definition.reminderTime.minute,
                    lastCleanedAt: $0.evaluation.schedule.lastCleanedAt, nextDueAt: $0.evaluation.schedule.dueDate,
                    notes: $0.notes, estimatedMinutes: $0.estimatedMinutes, priority: $0.definition.priority.rawValue,
                    isActive: $0.definition.isActive, assignmentMode: $0.definition.assignmentMode.rawValue,
                    designatedMemberID: $0.definition.designatedMember, rotationOrder: $0.definition.rotationOrder
                )
            },
            members: snapshot.members.map { .init(id: $0.id, displayName: $0.name, color: $0.color.rawValue, isActive: $0.isActive, role: $0.role.rawValue) },
            history: snapshot.logs
        )
        return try export.encoded()
    }
}

// MARK: - Accès génériques aux modèles

/// Modèle identifié par un UUID stable.
protocol IdentifiedModel: PersistentModel {
    var id: UUID { get }
    static func predicate(id: UUID) -> Predicate<Self>
}

/// Modèle synchronisé : métadonnées de version.
protocol SyncedModel: AnyObject {
    var modifiedAt: Date { get set }
    var modifiedBy: String { get set }
    var systemFields: Data? { get set }
}

extension Household: IdentifiedModel, SyncedModel {
    static func predicate(id: UUID) -> Predicate<Household> { #Predicate { $0.id == id } }
}

extension Room: IdentifiedModel, SyncedModel {
    static func predicate(id: UUID) -> Predicate<Room> { #Predicate { $0.id == id } }
}

extension CleaningItem: IdentifiedModel, SyncedModel {
    static func predicate(id: UUID) -> Predicate<CleaningItem> { #Predicate { $0.id == id } }
}

extension CleaningLog: IdentifiedModel, SyncedModel {
    static func predicate(id: UUID) -> Predicate<CleaningLog> { #Predicate { $0.id == id } }
}

extension Member: IdentifiedModel, SyncedModel {
    static func predicate(id: UUID) -> Predicate<Member> { #Predicate { $0.id == id } }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
