import Foundation
import SwiftData

/// Création du conteneur SwiftData.
///
/// La synchronisation automatique de SwiftData avec CloudKit est
/// explicitement désactivée : HomeFlow synchronise lui-même ses
/// enregistrements avec `CKSyncEngine`, ce qui permet le partage familial
/// (base partagée, CKShare) que SwiftData ne gère pas.
enum PersistenceController {
    struct Loaded {
        let container: ModelContainer
        /// Erreur du stockage sur disque ; non `nil` = stockage de secours en mémoire.
        let persistentStoreError: (any Error)?
    }

    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(HomeFlowSchema.models)
        let configuration = ModelConfiguration(
            "HomeFlow",
            schema: schema,
            isStoredInMemoryOnly: inMemory,
            allowsSave: true,
            groupContainer: .none,
            cloudKitDatabase: .none
        )
        return try ModelContainer(for: schema, configurations: [configuration])
    }

    /// En cas d'échec du stockage, l'app démarre en mémoire plutôt que de
    /// planter, et le signale. La base sur disque n'est jamais supprimée.
    static func load() -> Loaded {
        do {
            return Loaded(container: try makeContainer(), persistentStoreError: nil)
        } catch {
            do {
                return Loaded(container: try makeContainer(inMemory: true), persistentStoreError: error)
            } catch {
                fatalError("Impossible de créer le stockage de secours : \(error)")
            }
        }
    }
}
