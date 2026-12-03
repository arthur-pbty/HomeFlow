import Foundation

/// Couleurs de pièces et de membres, choisies pour rester lisibles en
/// mode clair comme en mode sombre (la teinte exacte est résolue par l'app).
public enum PaletteColor: String, Codable, CaseIterable, Sendable, Identifiable {
    case sage, ocean, sky, lavender, plum, rose, coral, amber, sand, slate

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .sage: "Sauge"
        case .ocean: "Océan"
        case .sky: "Ciel"
        case .lavender: "Lavande"
        case .plum: "Prune"
        case .rose: "Rose"
        case .coral: "Corail"
        case .amber: "Ambre"
        case .sand: "Sable"
        case .slate: "Ardoise"
        }
    }
}

/// Suggestion d'élément pour une pièce.
public struct ItemSuggestion: Hashable, Sendable, Identifiable {
    public var name: String
    public var systemImage: String
    public var kind: ItemKind
    public var frequency: Frequency
    public var estimatedMinutes: Int?

    public var id: String { name }

    public init(_ name: String, _ systemImage: String, _ kind: ItemKind, _ frequency: Frequency, minutes: Int? = nil) {
        self.name = name
        self.systemImage = systemImage
        self.kind = kind
        self.frequency = frequency
        self.estimatedMinutes = minutes
    }
}

/// Modèle de pièce prédéfini.
public struct RoomTemplate: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var systemImage: String
    public var color: PaletteColor
    /// Éléments proposés, avec des fréquences indicatives modifiables.
    public var suggestions: [ItemSuggestion]

    public init(id: String, name: String, systemImage: String, color: PaletteColor, suggestions: [ItemSuggestion]) {
        self.id = id
        self.name = name
        self.systemImage = systemImage
        self.color = color
        self.suggestions = suggestions
    }
}

public enum RoomTemplateLibrary {
    public static let all: [RoomTemplate] = [
        RoomTemplate(id: "kitchen", name: "Cuisine", systemImage: "fork.knife", color: .amber, suggestions: [
            ItemSuggestion("Plan de travail", "square.split.2x1", .object, .days(1), minutes: 5),
            ItemSuggestion("Évier", "sink", .object, .days(2), minutes: 5),
            ItemSuggestion("Plaques de cuisson", "flame", .object, .days(3), minutes: 10),
            ItemSuggestion("Four", "oven", .object, .months(1), minutes: 30),
            ItemSuggestion("Micro-ondes", "microwave", .object, .weeks(2), minutes: 10),
            ItemSuggestion("Réfrigérateur", "refrigerator", .object, .months(1), minutes: 30),
            ItemSuggestion("Congélateur", "snowflake", .object, .months(6), minutes: 60),
            ItemSuggestion("Lave-vaisselle", "dishwasher", .object, .months(1), minutes: 15),
            ItemSuggestion("Vider la poubelle", "trash", .task, .days(2), minutes: 3),
            ItemSuggestion("Nettoyer le sol", "humidity", .task, .days(7), minutes: 15),
            ItemSuggestion("Placards", "cabinet", .object, .months(3), minutes: 30),
            ItemSuggestion("Fenêtres", "window.vertical.closed", .object, .months(2), minutes: 20)
        ]),
        RoomTemplate(id: "living", name: "Salon", systemImage: "sofa", color: .sage, suggestions: [
            ItemSuggestion("Aspirateur", "wind", .task, .days(7), minutes: 15),
            ItemSuggestion("Dépoussiérer les meubles", "sparkles", .task, .weeks(2), minutes: 15),
            ItemSuggestion("Canapé", "sofa", .object, .months(1), minutes: 20),
            ItemSuggestion("Table basse", "table.furniture", .object, .days(3), minutes: 3),
            ItemSuggestion("Écran de télévision", "tv", .object, .weeks(2), minutes: 5),
            ItemSuggestion("Laver les vitres", "window.vertical.closed", .task, .months(2), minutes: 20),
            ItemSuggestion("Plantes", "leaf", .object, .days(7), minutes: 5)
        ]),
        RoomTemplate(id: "dining", name: "Salle à manger", systemImage: "table.furniture", color: .sand, suggestions: [
            ItemSuggestion("Table", "table.furniture", .object, .days(1), minutes: 3),
            ItemSuggestion("Chaises", "chair", .object, .weeks(2), minutes: 10),
            ItemSuggestion("Nettoyer le sol", "humidity", .task, .days(7), minutes: 15),
            ItemSuggestion("Luminaire", "lightbulb", .object, .months(3), minutes: 10)
        ]),
        RoomTemplate(id: "bedroom", name: "Chambre", systemImage: "bed.double", color: .lavender, suggestions: [
            ItemSuggestion("Changer les draps", "bed.double", .task, .weeks(2), minutes: 15),
            ItemSuggestion("Aspirateur", "wind", .task, .days(7), minutes: 10),
            ItemSuggestion("Dépoussiérer", "sparkles", .task, .weeks(2), minutes: 10),
            ItemSuggestion("Retourner le matelas", "arrow.triangle.2.circlepath", .task, .months(3), minutes: 10),
            ItemSuggestion("Armoire", "cabinet", .object, .months(3), minutes: 20),
            ItemSuggestion("Fenêtres", "window.vertical.closed", .object, .months(2), minutes: 15)
        ]),
        RoomTemplate(id: "kids", name: "Chambre d'enfant", systemImage: "teddybear", color: .coral, suggestions: [
            ItemSuggestion("Ranger les jouets", "shippingbox", .task, .days(2), minutes: 10),
            ItemSuggestion("Changer les draps", "bed.double", .task, .weeks(2), minutes: 15),
            ItemSuggestion("Aspirateur", "wind", .task, .days(7), minutes: 10),
            ItemSuggestion("Laver les peluches", "teddybear", .task, .months(3), minutes: 15),
            ItemSuggestion("Bureau", "pencil.and.ruler", .object, .days(7), minutes: 5)
        ]),
        RoomTemplate(id: "bathroom", name: "Salle de bain", systemImage: "shower", color: .ocean, suggestions: [
            ItemSuggestion("Douche", "shower", .object, .days(7), minutes: 15),
            ItemSuggestion("Baignoire", "bathtub", .object, .days(7), minutes: 15),
            ItemSuggestion("Lavabo", "sink", .object, .days(3), minutes: 5),
            ItemSuggestion("Miroir", "sparkle", .object, .days(7), minutes: 3),
            ItemSuggestion("Toilettes", "toilet", .object, .days(3), minutes: 10),
            ItemSuggestion("Nettoyer le sol", "humidity", .task, .days(7), minutes: 10),
            ItemSuggestion("Robinetterie", "drop", .object, .weeks(2), minutes: 5),
            ItemSuggestion("Joints", "square.grid.3x3", .object, .months(3), minutes: 30),
            ItemSuggestion("Tapis de bain", "rectangle.roundedbottom", .object, .weeks(2), minutes: 5),
            ItemSuggestion("Changer les serviettes", "hanger", .task, .days(7), minutes: 3)
        ]),
        RoomTemplate(id: "toilet", name: "Toilettes", systemImage: "toilet", color: .sky, suggestions: [
            ItemSuggestion("Cuvette", "toilet", .object, .days(3), minutes: 5),
            ItemSuggestion("Lave-mains", "sink", .object, .days(7), minutes: 3),
            ItemSuggestion("Nettoyer le sol", "humidity", .task, .days(7), minutes: 5),
            ItemSuggestion("Vider la poubelle", "trash", .task, .days(7), minutes: 2)
        ]),
        RoomTemplate(id: "entrance", name: "Entrée", systemImage: "door.left.hand.open", color: .slate, suggestions: [
            ItemSuggestion("Nettoyer le sol", "humidity", .task, .days(7), minutes: 10),
            ItemSuggestion("Paillasson", "rectangle.roundedbottom", .object, .weeks(2), minutes: 3),
            ItemSuggestion("Ranger les chaussures", "shoe", .task, .days(7), minutes: 5),
            ItemSuggestion("Porte d'entrée", "door.left.hand.closed", .object, .months(1), minutes: 5)
        ]),
        RoomTemplate(id: "office", name: "Bureau", systemImage: "desktopcomputer", color: .plum, suggestions: [
            ItemSuggestion("Bureau", "desktopcomputer", .object, .days(7), minutes: 5),
            ItemSuggestion("Clavier et souris", "keyboard", .object, .weeks(2), minutes: 5),
            ItemSuggestion("Écran", "display", .object, .weeks(2), minutes: 3),
            ItemSuggestion("Aspirateur", "wind", .task, .days(7), minutes: 10),
            ItemSuggestion("Trier les papiers", "doc.on.doc", .task, .months(1), minutes: 20)
        ]),
        RoomTemplate(id: "laundry", name: "Buanderie", systemImage: "washer", color: .sky, suggestions: [
            ItemSuggestion("Lave-linge (cycle d'entretien)", "washer", .object, .months(1), minutes: 5),
            ItemSuggestion("Filtre du sèche-linge", "dryer", .object, .weeks(2), minutes: 3),
            ItemSuggestion("Joint du hublot", "circle.dashed", .object, .months(1), minutes: 5),
            ItemSuggestion("Nettoyer le sol", "humidity", .task, .weeks(2), minutes: 10)
        ]),
        RoomTemplate(id: "garage", name: "Garage", systemImage: "car", color: .slate, suggestions: [
            ItemSuggestion("Balayer le sol", "wind", .task, .months(1), minutes: 20),
            ItemSuggestion("Ranger l'établi", "wrench.and.screwdriver", .task, .months(1), minutes: 20),
            ItemSuggestion("Trier les étagères", "shippingbox", .task, .months(6), minutes: 60),
            ItemSuggestion("Toiles d'araignée", "sparkles", .task, .months(3), minutes: 15)
        ]),
        RoomTemplate(id: "cellar", name: "Cave", systemImage: "archivebox", color: .sand, suggestions: [
            ItemSuggestion("Balayer le sol", "wind", .task, .months(3), minutes: 20),
            ItemSuggestion("Vérifier l'humidité", "humidity", .task, .months(1), minutes: 5),
            ItemSuggestion("Trier les cartons", "shippingbox", .task, .months(6), minutes: 45)
        ]),
        RoomTemplate(id: "terrace", name: "Terrasse", systemImage: "sun.max", color: .amber, suggestions: [
            ItemSuggestion("Balayer", "wind", .task, .weeks(2), minutes: 10),
            ItemSuggestion("Mobilier extérieur", "chair.lounge", .object, .months(1), minutes: 20),
            ItemSuggestion("Laver le sol", "humidity", .task, .months(3), minutes: 30)
        ]),
        RoomTemplate(id: "balcony", name: "Balcon", systemImage: "sun.horizon", color: .coral, suggestions: [
            ItemSuggestion("Balayer", "wind", .task, .weeks(2), minutes: 5),
            ItemSuggestion("Garde-corps", "square.split.1x2", .object, .months(2), minutes: 10),
            ItemSuggestion("Jardinières", "leaf", .object, .days(7), minutes: 5)
        ]),
        RoomTemplate(id: "garden", name: "Jardin", systemImage: "leaf", color: .sage, suggestions: [
            ItemSuggestion("Tondre la pelouse", "leaf", .task, .weeks(2), minutes: 45),
            ItemSuggestion("Ramasser les feuilles", "leaf.arrow.triangle.circlepath", .task, .weeks(2), minutes: 30),
            ItemSuggestion("Désherber", "camera.macro", .task, .months(1), minutes: 40),
            ItemSuggestion("Arroser", "drop", .task, .days(2), minutes: 10),
            ItemSuggestion("Mobilier de jardin", "chair.lounge", .object, .months(2), minutes: 20)
        ])
    ]

    public static func template(id: String) -> RoomTemplate? {
        all.first { $0.id == id }
    }

    /// Suggestions génériques pour une pièce personnalisée.
    public static let genericSuggestions: [ItemSuggestion] = [
        ItemSuggestion("Aspirateur", "wind", .task, .days(7), minutes: 10),
        ItemSuggestion("Nettoyer le sol", "humidity", .task, .days(7), minutes: 10),
        ItemSuggestion("Dépoussiérer", "sparkles", .task, .weeks(2), minutes: 10),
        ItemSuggestion("Fenêtres", "window.vertical.closed", .object, .months(2), minutes: 15),
        ItemSuggestion("Vider la poubelle", "trash", .task, .days(7), minutes: 2)
    ]

    /// Icônes proposées pour une pièce.
    public static let roomSymbols: [String] = [
        "fork.knife", "sofa", "table.furniture", "bed.double", "teddybear", "shower", "bathtub", "toilet",
        "door.left.hand.open", "desktopcomputer", "washer", "car", "archivebox", "sun.max", "sun.horizon",
        "leaf", "house", "stairs", "books.vertical", "dumbbell", "gamecontroller", "music.note.house",
        "pawprint", "tree", "tent", "sparkles"
    ]

    /// Icônes proposées pour un élément.
    public static let itemSymbols: [String] = [
        "sparkles", "wind", "humidity", "drop", "trash", "sink", "shower", "bathtub", "toilet",
        "refrigerator", "oven", "microwave", "dishwasher", "flame", "washer", "dryer", "sofa",
        "bed.double", "table.furniture", "chair", "cabinet", "window.vertical.closed", "lightbulb",
        "tv", "desktopcomputer", "keyboard", "leaf", "pawprint", "car", "shippingbox", "hanger",
        "tshirt", "square.grid.3x3", "spray.sprinkler", "fan", "air.purifier", "door.left.hand.closed"
    ]
}
