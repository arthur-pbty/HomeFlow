import CloudKit
import Foundation
import HomeFlowCore

/// Conversion entre modèles SwiftData et `CKRecord`.
enum RecordMapper {
    // MARK: - Champs système

    static func archiveSystemFields(of record: CKRecord) -> Data {
        let coder = NSKeyedArchiver(requiringSecureCoding: true)
        record.encodeSystemFields(with: coder)
        coder.finishEncoding()
        return coder.encodedData
    }

    static func unarchiveRecord(_ data: Data?) -> CKRecord? {
        guard let data, let coder = try? NSKeyedUnarchiver(forReadingFrom: data) else { return nil }
        coder.requiresSecureCoding = true
        let record = CKRecord(coder: coder)
        coder.finishDecoding()
        return record
    }

    /// Enregistrement de base : reprend l'étiquette de version connue.
    static func base(_ type: RecordKind, recordID: CKRecord.ID, systemFields: Data?) -> CKRecord {
        if let record = unarchiveRecord(systemFields), record.recordID == recordID {
            return record
        }
        return CKRecord(recordType: type.rawValue, recordID: recordID)
    }

    static func version(of record: CKRecord) -> RecordVersion {
        RecordVersion(
            modifiedAt: record["modifiedAt"] as? Date ?? record.modificationDate ?? .distantPast,
            deviceID: record["modifiedBy"] as? String ?? ""
        )
    }

    private static func stamp(_ record: CKRecord, _ model: some SyncedModel) {
        record["modifiedAt"] = model.modifiedAt as CKRecordValue
        record["modifiedBy"] = model.modifiedBy as CKRecordValue
    }

    private static func string(_ r: CKRecord, _ k: String) -> String? { r[k] as? String }
    private static func int(_ r: CKRecord, _ k: String) -> Int? { (r[k] as? NSNumber)?.intValue }
    private static func bool(_ r: CKRecord, _ k: String) -> Bool? { (r[k] as? NSNumber)?.boolValue }
    private static func date(_ r: CKRecord, _ k: String) -> Date? { r[k] as? Date }
    private static func uuid(_ r: CKRecord, _ k: String) -> UUID? { (r[k] as? String).flatMap(UUID.init(uuidString:)) }

    private static func applyStamp(_ record: CKRecord, to model: some SyncedModel) {
        if let date = date(record, "modifiedAt") { model.modifiedAt = date }
        model.modifiedBy = string(record, "modifiedBy") ?? ""
        model.systemFields = archiveSystemFields(of: record)
    }

    // MARK: - Foyer

    static func record(for model: Household, recordID: CKRecord.ID) -> CKRecord {
        let r = base(.household, recordID: recordID, systemFields: model.systemFields)
        r["name"] = model.name as CKRecordValue
        r["mode"] = model.modeRaw as CKRecordValue
        r["reminderHour"] = model.defaultReminderHour as CKRecordValue
        r["reminderMinute"] = model.defaultReminderMinute as CKRecordValue
        r["createdAt"] = model.createdAt as CKRecordValue
        stamp(r, model)
        return r
    }

    static func apply(_ r: CKRecord, to model: Household) {
        model.name = string(r, "name") ?? model.name
        model.modeRaw = string(r, "mode") ?? model.modeRaw
        model.defaultReminderHour = int(r, "reminderHour") ?? model.defaultReminderHour
        model.defaultReminderMinute = int(r, "reminderMinute") ?? model.defaultReminderMinute
        model.createdAt = date(r, "createdAt") ?? model.createdAt
        applyStamp(r, to: model)
    }

    // MARK: - Pièce

    static func record(for model: Room, recordID: CKRecord.ID) -> CKRecord {
        let r = base(.room, recordID: recordID, systemFields: model.systemFields)
        r["name"] = model.name as CKRecordValue
        r["symbol"] = model.symbol as CKRecordValue
        r["color"] = model.colorRaw as CKRecordValue
        r["sortOrder"] = model.sortOrder as CKRecordValue
        r["notificationsEnabled"] = model.notificationsEnabled as CKRecordValue
        r["templateID"] = model.templateID as CKRecordValue?
        r["createdAt"] = model.createdAt as CKRecordValue
        stamp(r, model)
        return r
    }

    static func apply(_ r: CKRecord, to model: Room) {
        model.name = string(r, "name") ?? model.name
        model.symbol = string(r, "symbol") ?? model.symbol
        model.colorRaw = string(r, "color") ?? model.colorRaw
        model.sortOrder = int(r, "sortOrder") ?? model.sortOrder
        model.notificationsEnabled = bool(r, "notificationsEnabled") ?? model.notificationsEnabled
        model.templateID = string(r, "templateID")
        model.createdAt = date(r, "createdAt") ?? model.createdAt
        applyStamp(r, to: model)
    }

    // MARK: - Élément

    static func record(for model: CleaningItem, recordID: CKRecord.ID) -> CKRecord {
        let r = base(.item, recordID: recordID, systemFields: model.systemFields)
        r["roomID"] = model.roomID.uuidString as CKRecordValue
        r["name"] = model.name as CKRecordValue
        r["symbol"] = model.symbol as CKRecordValue
        r["kind"] = model.kindRaw as CKRecordValue
        r["notes"] = model.notes as CKRecordValue
        r["estimatedMinutes"] = model.estimatedMinutes as CKRecordValue?
        r["priority"] = model.priorityRaw as CKRecordValue
        r["frequencyValue"] = model.frequencyValue as CKRecordValue
        r["frequencyUnit"] = model.frequencyUnitRaw as CKRecordValue
        r["reminderHour"] = model.reminderHour as CKRecordValue
        r["reminderMinute"] = model.reminderMinute as CKRecordValue
        r["initialLastCleanedAt"] = model.initialLastCleanedAt as CKRecordValue?
        r["firstDueDate"] = model.firstDueDate as CKRecordValue?
        r["snoozedUntil"] = model.snoozedUntil as CKRecordValue?
        r["snoozedAt"] = model.snoozedAt as CKRecordValue?
        r["isActive"] = model.isActive as CKRecordValue
        r["notificationsEnabled"] = model.notificationsEnabled as CKRecordValue
        r["assignmentMode"] = model.assignmentModeRaw as CKRecordValue
        r["designatedMemberID"] = model.designatedMemberID?.uuidString as CKRecordValue?
        r["rotationOrder"] = model.rotationOrderRaw as CKRecordValue
        r["rotationExcluded"] = model.rotationExcludedRaw as CKRecordValue
        r["manualNextMemberID"] = model.manualNextMemberID?.uuidString as CKRecordValue?
        r["manualNextSetAt"] = model.manualNextSetAt as CKRecordValue?
        r["createdAt"] = model.createdAt as CKRecordValue
        stamp(r, model)
        return r
    }

    static func apply(_ r: CKRecord, to model: CleaningItem) {
        model.roomID = uuid(r, "roomID") ?? model.roomID
        model.name = string(r, "name") ?? model.name
        model.symbol = string(r, "symbol") ?? model.symbol
        model.kindRaw = string(r, "kind") ?? model.kindRaw
        model.notes = string(r, "notes") ?? ""
        model.estimatedMinutes = int(r, "estimatedMinutes")
        model.priorityRaw = int(r, "priority") ?? model.priorityRaw
        model.frequencyValue = int(r, "frequencyValue") ?? model.frequencyValue
        model.frequencyUnitRaw = string(r, "frequencyUnit") ?? model.frequencyUnitRaw
        model.reminderHour = int(r, "reminderHour") ?? model.reminderHour
        model.reminderMinute = int(r, "reminderMinute") ?? model.reminderMinute
        model.initialLastCleanedAt = date(r, "initialLastCleanedAt")
        model.firstDueDate = date(r, "firstDueDate")
        model.snoozedUntil = date(r, "snoozedUntil")
        model.snoozedAt = date(r, "snoozedAt")
        model.isActive = bool(r, "isActive") ?? model.isActive
        model.notificationsEnabled = bool(r, "notificationsEnabled") ?? model.notificationsEnabled
        model.assignmentModeRaw = string(r, "assignmentMode") ?? model.assignmentModeRaw
        model.designatedMemberID = uuid(r, "designatedMemberID")
        model.rotationOrderRaw = string(r, "rotationOrder") ?? ""
        model.rotationExcludedRaw = string(r, "rotationExcluded") ?? ""
        model.manualNextMemberID = uuid(r, "manualNextMemberID")
        model.manualNextSetAt = date(r, "manualNextSetAt")
        model.createdAt = date(r, "createdAt") ?? model.createdAt
        applyStamp(r, to: model)
    }

    // MARK: - Historique

    static func record(for model: CleaningLog, recordID: CKRecord.ID) -> CKRecord {
        let r = base(.log, recordID: recordID, systemFields: model.systemFields)
        r["taskID"] = model.taskID.uuidString as CKRecordValue
        r["roomID"] = model.roomID.uuidString as CKRecordValue
        r["taskName"] = model.taskName as CKRecordValue
        r["roomName"] = model.roomName as CKRecordValue
        r["cleanedAt"] = model.cleanedAt as CKRecordValue
        r["recordedAt"] = model.recordedAt as CKRecordValue
        r["performedByID"] = model.performedByID?.uuidString as CKRecordValue?
        r["responsibleID"] = model.responsibleID?.uuidString as CKRecordValue?
        r["dueAt"] = model.dueAt as CKRecordValue?
        r["note"] = model.note as CKRecordValue
        stamp(r, model)
        return r
    }

    static func apply(_ r: CKRecord, to model: CleaningLog) {
        model.taskID = uuid(r, "taskID") ?? model.taskID
        model.roomID = uuid(r, "roomID") ?? model.roomID
        model.taskName = string(r, "taskName") ?? model.taskName
        model.roomName = string(r, "roomName") ?? model.roomName
        model.cleanedAt = date(r, "cleanedAt") ?? model.cleanedAt
        model.recordedAt = date(r, "recordedAt") ?? model.recordedAt
        model.performedByID = uuid(r, "performedByID")
        model.responsibleID = uuid(r, "responsibleID")
        model.dueAt = date(r, "dueAt")
        model.note = string(r, "note") ?? ""
        applyStamp(r, to: model)
    }

    // MARK: - Membre

    static func record(for model: Member, recordID: CKRecord.ID) -> CKRecord {
        let r = base(.member, recordID: recordID, systemFields: model.systemFields)
        r["displayName"] = model.displayName as CKRecordValue
        r["color"] = model.colorRaw as CKRecordValue
        r["avatarSymbol"] = model.avatarSymbol as CKRecordValue?
        r["isActive"] = model.isActive as CKRecordValue
        r["role"] = model.roleRaw as CKRecordValue
        r["sortOrder"] = model.sortOrder as CKRecordValue
        r["createdAt"] = model.createdAt as CKRecordValue
        stamp(r, model)
        return r
    }

    static func apply(_ r: CKRecord, to model: Member) {
        model.displayName = string(r, "displayName") ?? model.displayName
        model.colorRaw = string(r, "color") ?? model.colorRaw
        model.avatarSymbol = string(r, "avatarSymbol")
        model.isActive = bool(r, "isActive") ?? model.isActive
        model.roleRaw = string(r, "role") ?? model.roleRaw
        model.sortOrder = int(r, "sortOrder") ?? model.sortOrder
        model.createdAt = date(r, "createdAt") ?? model.createdAt
        applyStamp(r, to: model)
    }
}
