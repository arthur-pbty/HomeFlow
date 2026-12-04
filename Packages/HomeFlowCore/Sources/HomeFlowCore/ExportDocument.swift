import Foundation

/// Export lisible de toutes les données d'un foyer (JSON).
public struct HouseholdExport: Codable, Sendable {
    public struct Room: Codable, Sendable {
        public var id: UUID
        public var name: String
        public var systemImage: String
        public var color: String
        public var sortOrder: Int

        public init(id: UUID, name: String, systemImage: String, color: String, sortOrder: Int) {
            self.id = id
            self.name = name
            self.systemImage = systemImage
            self.color = color
            self.sortOrder = sortOrder
        }
    }

    public struct Item: Codable, Sendable {
        public var id: UUID
        public var roomID: UUID
        public var name: String
        public var kind: String
        public var frequencyValue: Int
        public var frequencyUnit: String
        public var reminderHour: Int
        public var reminderMinute: Int
        public var lastCleanedAt: Date?
        public var nextDueAt: Date?
        public var notes: String
        public var estimatedMinutes: Int?
        public var priority: Int
        public var isActive: Bool
        public var assignmentMode: String
        public var designatedMemberID: UUID?
        public var rotationOrder: [UUID]

        public init(
            id: UUID, roomID: UUID, name: String, kind: String, frequencyValue: Int, frequencyUnit: String,
            reminderHour: Int, reminderMinute: Int, lastCleanedAt: Date?, nextDueAt: Date?, notes: String,
            estimatedMinutes: Int?, priority: Int, isActive: Bool, assignmentMode: String,
            designatedMemberID: UUID?, rotationOrder: [UUID]
        ) {
            self.id = id
            self.roomID = roomID
            self.name = name
            self.kind = kind
            self.frequencyValue = frequencyValue
            self.frequencyUnit = frequencyUnit
            self.reminderHour = reminderHour
            self.reminderMinute = reminderMinute
            self.lastCleanedAt = lastCleanedAt
            self.nextDueAt = nextDueAt
            self.notes = notes
            self.estimatedMinutes = estimatedMinutes
            self.priority = priority
            self.isActive = isActive
            self.assignmentMode = assignmentMode
            self.designatedMemberID = designatedMemberID
            self.rotationOrder = rotationOrder
        }
    }

    public struct Member: Codable, Sendable {
        public var id: UUID
        public var displayName: String
        public var color: String
        public var isActive: Bool
        public var role: String

        public init(id: UUID, displayName: String, color: String, isActive: Bool, role: String) {
            self.id = id
            self.displayName = displayName
            self.color = color
            self.isActive = isActive
            self.role = role
        }
    }

    public var formatVersion: Int
    public var exportedAt: Date
    public var householdName: String
    public var mode: String
    public var rooms: [Room]
    public var items: [Item]
    public var members: [Member]
    public var history: [CleaningLogRecord]

    public init(exportedAt: Date, householdName: String, mode: String, rooms: [Room], items: [Item], members: [Member], history: [CleaningLogRecord]) {
        self.formatVersion = 1
        self.exportedAt = exportedAt
        self.householdName = householdName
        self.mode = mode
        self.rooms = rooms
        self.items = items
        self.members = members
        self.history = history
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    public static func decode(_ data: Data) throws -> HouseholdExport {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(HouseholdExport.self, from: data)
    }
}
