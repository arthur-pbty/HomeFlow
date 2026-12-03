import Foundation

/// Mode d'attribution d'un élément en mode famille.
public enum AssignmentMode: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Tâche commune : n'importe quel membre peut la faire.
    case everyone
    /// Un membre précis est responsable.
    case designated
    /// La responsabilité tourne entre les membres après chaque nettoyage.
    case rotation

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .everyone: "Tout le monde"
        case .designated: "Personne désignée"
        case .rotation: "Rotation"
        }
    }

    public var systemImage: String {
        switch self {
        case .everyone: "person.3"
        case .designated: "person.crop.circle"
        case .rotation: "arrow.triangle.2.circlepath"
        }
    }
}

/// Responsable effectif du cycle en cours.
public enum Responsibility: Hashable, Sendable {
    /// Tout le monde (ou mode individuel).
    case everyone
    /// Un membre précis.
    case member(UUID)
    /// Personne n'est disponible (membre désigné inactif, rotation vide…).
    case unassigned

    public var memberID: UUID? {
        if case .member(let id) = self { return id }
        return nil
    }
}

/// Paramètres de rotation d'un élément.
public struct RotationConfiguration: Hashable, Sendable {
    /// Ordre complet de rotation (y compris les membres exclus).
    public var order: [UUID]
    /// Membres temporairement exclus de la rotation.
    public var excluded: Set<UUID>
    /// Responsable du dernier cycle terminé (dernier nettoyage validé).
    public var lastResponsible: UUID?
    /// Prochain responsable désigné manuellement, s'il est postérieur au dernier nettoyage.
    public var manualNext: UUID?

    public init(order: [UUID], excluded: Set<UUID> = [], lastResponsible: UUID? = nil, manualNext: UUID? = nil) {
        self.order = order
        self.excluded = excluded
        self.lastResponsible = lastResponsible
        self.manualNext = manualNext
    }
}

/// Règles de rotation familiale. Toutes les fonctions sont pures :
/// le responsable courant est recalculé à partir de l'historique, ce qui
/// garantit le même résultat sur tous les appareils synchronisés.
public enum FamilyRotationEngine {
    /// Membres pouvant recevoir la tâche, dans l'ordre de rotation.
    public static func eligibleMembers(order: [UUID], excluded: Set<UUID>, activeMembers: Set<UUID>) -> [UUID] {
        var seen = Set<UUID>()
        return order.filter { id in
            guard !excluded.contains(id), activeMembers.contains(id), !seen.contains(id) else { return false }
            seen.insert(id)
            return true
        }
    }

    /// Membre suivant `member` dans l'ordre, en sautant les membres exclus
    /// ou inactifs. Si `member` n'est pas (ou plus) dans l'ordre, on
    /// repart du premier membre éligible.
    public static func member(after member: UUID?, order: [UUID], excluded: Set<UUID>, activeMembers: Set<UUID>) -> UUID? {
        let eligible = eligibleMembers(order: order, excluded: excluded, activeMembers: activeMembers)
        guard !eligible.isEmpty else { return nil }
        guard let member, let index = order.firstIndex(of: member) else { return eligible.first }
        for offset in 1...order.count {
            let candidate = order[(index + offset) % order.count]
            if eligible.contains(candidate) { return candidate }
        }
        return eligible.first
    }

    /// Responsable du cycle en cours pour une rotation.
    public static func currentResponsible(_ configuration: RotationConfiguration, activeMembers: Set<UUID>) -> UUID? {
        let eligible = eligibleMembers(order: configuration.order, excluded: configuration.excluded, activeMembers: activeMembers)
        if let manual = configuration.manualNext, eligible.contains(manual) {
            return manual
        }
        guard let last = configuration.lastResponsible else { return eligible.first }
        return member(after: last, order: configuration.order, excluded: configuration.excluded, activeMembers: activeMembers)
    }

    /// Responsabilité effective d'un élément.
    public static func responsibility(
        isFamilyMode: Bool,
        mode: AssignmentMode,
        designatedMember: UUID?,
        rotation: RotationConfiguration,
        activeMembers: Set<UUID>
    ) -> Responsibility {
        guard isFamilyMode else { return .everyone }
        switch mode {
        case .everyone:
            return .everyone
        case .designated:
            guard let designatedMember, activeMembers.contains(designatedMember) else { return .unassigned }
            return .member(designatedMember)
        case .rotation:
            guard let id = currentResponsible(rotation, activeMembers: activeMembers) else { return .unassigned }
            return .member(id)
        }
    }

    /// Ordre de rotation nettoyé : supprime les doublons et les membres
    /// supprimés, puis ajoute à la fin les membres actifs absents.
    public static func normalizedOrder(_ order: [UUID], knownMembers: [UUID], appendMissing: Bool) -> [UUID] {
        let known = Set(knownMembers)
        var seen = Set<UUID>()
        var result = order.filter { known.contains($0) && seen.insert($0).inserted }
        if appendMissing {
            for id in knownMembers where !seen.contains(id) {
                result.append(id)
                seen.insert(id)
            }
        }
        return result
    }
}
