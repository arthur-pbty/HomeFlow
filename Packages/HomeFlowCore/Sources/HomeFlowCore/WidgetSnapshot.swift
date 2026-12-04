import Foundation

/// Données publiées par l'app pour les widgets (fichier JSON dans le
/// groupe d'apps). Le widget n'accède jamais directement à la base.
public struct WidgetSnapshot: Codable, Hashable, Sendable {
    public struct Item: Codable, Hashable, Sendable, Identifiable {
        public var id: UUID
        public var name: String
        public var roomName: String
        public var roomSymbol: String
        public var roomColor: String
        public var dueAt: Date?
        public var status: TaskStatus
        public var responsibleName: String?

        public init(id: UUID, name: String, roomName: String, roomSymbol: String, roomColor: String, dueAt: Date?, status: TaskStatus, responsibleName: String?) {
            self.id = id
            self.name = name
            self.roomName = roomName
            self.roomSymbol = roomSymbol
            self.roomColor = roomColor
            self.dueAt = dueAt
            self.status = status
            self.responsibleName = responsibleName
        }
    }

    public var generatedAt: Date
    public var householdName: String
    public var isFamilyMode: Bool
    public var doneToday: Int
    public var remainingToday: Int
    public var overdueCount: Int
    /// Éléments à faire (retards et aujourd'hui), puis à venir, triés par urgence.
    public var items: [Item]

    public init(generatedAt: Date, householdName: String, isFamilyMode: Bool, doneToday: Int, remainingToday: Int, overdueCount: Int, items: [Item]) {
        self.generatedAt = generatedAt
        self.householdName = householdName
        self.isFamilyMode = isFamilyMode
        self.doneToday = doneToday
        self.remainingToday = remainingToday
        self.overdueCount = overdueCount
        self.items = items
    }

    public var progress: Double {
        let total = doneToday + remainingToday
        return total == 0 ? 1 : Double(doneToday) / Double(total)
    }

    public static let fileName = "widget-snapshot.json"

    public static let placeholder = WidgetSnapshot(
        generatedAt: .now, householdName: "Ma maison", isFamilyMode: false,
        doneToday: 2, remainingToday: 3, overdueCount: 1,
        items: [
            Item(id: UUID(), name: "Douche", roomName: "Salle de bain", roomSymbol: "shower", roomColor: "ocean", dueAt: .now, status: .overdue, responsibleName: nil),
            Item(id: UUID(), name: "Plan de travail", roomName: "Cuisine", roomSymbol: "fork.knife", roomColor: "amber", dueAt: .now, status: .dueToday, responsibleName: nil),
            Item(id: UUID(), name: "Aspirateur", roomName: "Salon", roomSymbol: "sofa", roomColor: "sage", dueAt: .now.addingTimeInterval(86_400), status: .soon, responsibleName: nil)
        ]
    )
}
