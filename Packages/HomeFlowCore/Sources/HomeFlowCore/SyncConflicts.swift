import Foundation

/// Métadonnées de version d'un enregistrement synchronisé.
public struct RecordVersion: Hashable, Sendable {
    public var modifiedAt: Date
    /// Identifiant de l'appareil auteur de la modification (départage les égalités).
    public var deviceID: String

    public init(modifiedAt: Date, deviceID: String) {
        self.modifiedAt = modifiedAt
        self.deviceID = deviceID
    }
}

/// Stratégie de résolution des conflits de synchronisation.
///
/// - Les nettoyages sont des entrées d'historique **ajoutées** (jamais
///   fusionnées) : deux membres qui nettoient en même temps produisent deux
///   entrées, et l'échéance comme la rotation sont recalculées à partir de
///   l'historique complet. Ce cas courant ne crée donc aucun conflit.
/// - Pour les autres enregistrements (pièce, élément, membre, foyer), la
///   modification la plus récente l'emporte, de façon déterministe : en
///   cas d'égalité, l'identifiant d'appareil le plus grand gagne, si bien
///   que tous les appareils convergent vers la même version.
public enum ConflictResolver {
    public enum Winner: Equatable, Sendable {
        case local
        case server
    }

    public static func resolve(local: RecordVersion, server: RecordVersion) -> Winner {
        if local.modifiedAt != server.modifiedAt {
            return local.modifiedAt > server.modifiedAt ? .local : .server
        }
        return local.deviceID > server.deviceID ? .local : .server
    }

    /// Doublon probable : même élément nettoyé deux fois en quelques minutes
    /// (deux membres ont validé presque en même temps).
    public static func isNearDuplicate(_ a: CleaningLogRecord, _ b: CleaningLogRecord, tolerance: TimeInterval = 10 * 60) -> Bool {
        a.id != b.id && a.taskID == b.taskID && abs(a.cleanedAt.timeIntervalSince(b.cleanedAt)) <= tolerance
    }
}
