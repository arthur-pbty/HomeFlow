import CloudKit
import Foundation
import HomeFlowCore
import Observation
import SwiftData

/// Délégué `CKSyncEngine` sans isolement, qui relaie vers le service
/// (isolé sur le MainActor) via des fermetures `Sendable`.
final class SyncEngineDelegateProxy: CKSyncEngineDelegate {
    let eventHandler: @Sendable (CKSyncEngine.Event, CKSyncEngine) async -> Void
    let batchProvider: @Sendable (CKSyncEngine.SendChangesContext, CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch?

    init(
        eventHandler: @escaping @Sendable (CKSyncEngine.Event, CKSyncEngine) async -> Void,
        batchProvider: @escaping @Sendable (CKSyncEngine.SendChangesContext, CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch?
    ) {
        self.eventHandler = eventHandler
        self.batchProvider = batchProvider
    }

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        await eventHandler(event, syncEngine)
    }

    func nextRecordZoneChangeBatch(_ context: CKSyncEngine.SendChangesContext, syncEngine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        await batchProvider(context, syncEngine)
    }
}

/// Synchronisation iCloud des foyers avec `CKSyncEngine`.
///
/// - Chaque foyer synchronisé occupe une zone CloudKit dédiée
///   (`household-<uuid>`) dans la base privée de son créateur.
/// - Le partage familial utilise un `CKShare` de zone : les membres invités
///   voient la zone dans leur base partagée (second moteur).
/// - Les données restent locales d'abord : l'app fonctionne hors ligne et
///   le moteur envoie les changements en attente dès que le réseau revient.
/// - Conflits : voir `ConflictResolver` (historique en ajout seul,
///   dernière modification gagnante pour le reste).
@MainActor
@Observable
final class CloudSyncService {
    enum Status: Equatable {
        /// Build sans capacité iCloud (non signé / SideStore).
        case disabledInBuild
        case checking
        case noAccount
        case restricted
        case temporarilyUnavailable
        case available
    }

    private(set) var status: Status = .checking
    private(set) var lastSyncDate: Date?
    private(set) var lastErrorMessage: String?
    private(set) var isSyncing = false

    private let store: HomeStore
    private let container: CKContainer?
    private var privateEngine: CKSyncEngine?
    private var sharedEngine: CKSyncEngine?
    private var proxy: SyncEngineDelegateProxy?

    static let zonePrefix = "household-"

    init(store: HomeStore) {
        self.store = store
        if AppConfiguration.isCloudSyncBuildEnabled, let identifier = AppConfiguration.cloudKitContainerIdentifier {
            container = CKContainer(identifier: identifier)
        } else {
            container = nil
            status = .disabledInBuild
        }
    }

    var isAvailable: Bool { status == .available }

    // MARK: - Démarrage

    func start() async {
        guard let container else { return }
        await refreshAccountStatus()
        guard status == .available, privateEngine == nil else { return }

        let proxy = SyncEngineDelegateProxy(
            eventHandler: { [weak self] event, engine in
                await self?.handle(event, engine: engine)
            },
            batchProvider: { [weak self] context, engine in
                await self?.nextBatch(context, engine: engine)
            }
        )
        self.proxy = proxy

        var privateConfig = CKSyncEngine.Configuration(
            database: container.privateCloudDatabase,
            stateSerialization: loadState(.privateCloud),
            delegate: proxy
        )
        privateConfig.automaticallySync = true
        privateEngine = CKSyncEngine(privateConfig)

        var sharedConfig = CKSyncEngine.Configuration(
            database: container.sharedCloudDatabase,
            stateSerialization: loadState(.sharedCloud),
            delegate: proxy
        )
        sharedConfig.automaticallySync = true
        sharedEngine = CKSyncEngine(sharedConfig)

        await syncNow()
    }

    func refreshAccountStatus() async {
        guard let container else {
            status = .disabledInBuild
            return
        }
        do {
            switch try await container.accountStatus() {
            case .available: status = .available
            case .noAccount: status = .noAccount
            case .restricted: status = .restricted
            case .temporarilyUnavailable, .couldNotDetermine: status = .temporarilyUnavailable
            @unknown default: status = .temporarilyUnavailable
            }
        } catch {
            status = .temporarilyUnavailable
            lastErrorMessage = error.localizedDescription
        }
    }

    /// Récupère puis envoie les changements (ouverture, premier plan, minuterie).
    func syncNow() async {
        guard status == .available else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            try await privateEngine?.fetchChanges()
            try await sharedEngine?.fetchChanges()
            try await privateEngine?.sendChanges()
            try await sharedEngine?.sendChanges()
            lastSyncDate = Date()
            lastErrorMessage = nil
        } catch {
            lastErrorMessage = Self.describe(error)
        }
    }

    // MARK: - Changements locaux

    /// Appelé par le `HomeStore` après chaque enregistrement local.
    func recordsChanged(saved: [RecordRef], deleted: [RecordRef]) {
        guard status == .available else { return }
        for ref in saved {
            guard let (scope, zoneID) = zone(for: ref.householdID), let engine = engine(for: scope) else { continue }
            engine.state.add(pendingRecordZoneChanges: [.saveRecord(CKRecord.ID(recordName: ref.id.uuidString, zoneID: zoneID))])
        }
        for ref in deleted {
            if ref.kind == .household {
                // Le foyer est supprimé localement : on supprime sa zone
                // (propriétaire) ou on quitte le partage (invité).
                guard let info = knownZones[ref.householdID], let engine = engine(for: info.scope) else { continue }
                engine.state.add(pendingDatabaseChanges: [.deleteZone(info.zoneID)])
                knownZones[ref.householdID] = nil
                continue
            }
            guard let (scope, zoneID) = zone(for: ref.householdID), let engine = engine(for: scope) else { continue }
            engine.state.add(pendingRecordZoneChanges: [.deleteRecord(CKRecord.ID(recordName: ref.id.uuidString, zoneID: zoneID))])
        }
    }

    /// Mémoire des zones connues, pour pouvoir supprimer celle d'un foyer
    /// qui n'existe plus localement.
    private var knownZones: [UUID: (scope: SyncScope, zoneID: CKRecordZone.ID)] = [:]

    private func zone(for householdID: UUID) -> (SyncScope, CKRecordZone.ID)? {
        guard let household = store.model(Household.self, id: householdID) else { return nil }
        let scope = household.syncScope
        guard scope != .local else { return nil }
        let zoneID = Self.zoneID(for: householdID, scope: scope, ownerName: household.zoneOwnerName)
        knownZones[householdID] = (scope, zoneID)
        return (scope, zoneID)
    }

    static func zoneID(for householdID: UUID, scope: SyncScope, ownerName: String?) -> CKRecordZone.ID {
        let name = zonePrefix + householdID.uuidString
        if scope == .sharedCloud, let ownerName {
            return CKRecordZone.ID(zoneName: name, ownerName: ownerName)
        }
        return CKRecordZone.ID(zoneName: name, ownerName: CKCurrentUserDefaultName)
    }

    static func householdID(from zoneID: CKRecordZone.ID) -> UUID? {
        guard zoneID.zoneName.hasPrefix(zonePrefix) else { return nil }
        return UUID(uuidString: String(zoneID.zoneName.dropFirst(zonePrefix.count)))
    }

    private func engine(for scope: SyncScope) -> CKSyncEngine? {
        switch scope {
        case .local: nil
        case .privateCloud: privateEngine
        case .sharedCloud: sharedEngine
        }
    }

    /// Active la synchronisation iCloud d'un foyer local (propriétaire).
    func enableSync(for householdID: UUID) async {
        guard status == .available, let engine = privateEngine,
              let household = store.model(Household.self, id: householdID) else { return }
        if household.syncScope == .local {
            household.syncScope = .privateCloud
            try? store.context.save()
        }
        guard household.syncScope == .privateCloud else { return }
        let zoneID = Self.zoneID(for: householdID, scope: .privateCloud, ownerName: nil)
        knownZones[householdID] = (.privateCloud, zoneID)
        engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
        let ids = allRecordIDs(in: householdID)
        engine.state.add(pendingRecordZoneChanges: ids.map { .saveRecord(CKRecord.ID(recordName: $0.uuidString, zoneID: zoneID)) })
        store.reload()
        await syncNow()
    }

    private func allRecordIDs(in householdID: UUID) -> [UUID] {
        let hid = householdID
        var ids: [UUID] = [hid]
        ids += ((try? store.context.fetch(FetchDescriptor<Room>(predicate: #Predicate { $0.householdID == hid }))) ?? []).map(\.id)
        ids += ((try? store.context.fetch(FetchDescriptor<Member>(predicate: #Predicate { $0.householdID == hid }))) ?? []).map(\.id)
        ids += ((try? store.context.fetch(FetchDescriptor<CleaningItem>(predicate: #Predicate { $0.householdID == hid }))) ?? []).map(\.id)
        ids += ((try? store.context.fetch(FetchDescriptor<CleaningLog>(predicate: #Predicate { $0.householdID == hid }))) ?? []).map(\.id)
        return ids
    }

    // MARK: - Partage

    var cloudContainer: CKContainer? { container }

    /// Retourne (en le créant si besoin) le partage de zone du foyer.
    func share(for householdID: UUID) async throws -> CKShare {
        guard let container, status == .available else { throw SyncError.unavailable }
        guard let household = store.model(Household.self, id: householdID) else { throw SyncError.unknownHousehold }
        guard household.syncScope != .sharedCloud else { throw SyncError.notOwner }
        if household.syncScope == .local {
            await enableSync(for: householdID)
        }
        let database = container.privateCloudDatabase
        let zoneID = Self.zoneID(for: householdID, scope: .privateCloud, ownerName: nil)
        _ = try await database.save(CKRecordZone(zoneID: zoneID))
        try await privateEngine?.sendChanges()

        let shareID = CKRecord.ID(recordName: CKRecordNameZoneWideShare, zoneID: zoneID)
        if let existing = try? await database.record(for: shareID) as? CKShare {
            return existing
        }
        let share = CKShare(recordZoneID: zoneID)
        share[CKShare.SystemFieldKey.title] = household.name as CKRecordValue
        share.publicPermission = .none
        let result = try await database.modifyRecords(saving: [share], deleting: [])
        if let saved = try result.saveResults[shareID]?.get() as? CKShare {
            return saved
        }
        return share
    }

    /// Accepte une invitation reçue (lien iCloud) et récupère le foyer.
    func accept(_ metadata: CKShare.Metadata) async {
        guard let container else { return }
        if privateEngine == nil { await start() }
        do {
            _ = try await container.accept(metadata)
            try await sharedEngine?.fetchChanges()
            if let id = Self.householdID(from: metadata.share.recordID.zoneID) {
                store.switchHousehold(to: id)
            }
            lastSyncDate = Date()
        } catch {
            lastErrorMessage = Self.describe(error)
        }
    }

    enum SyncError: LocalizedError {
        case unavailable
        case unknownHousehold
        case notOwner

        var errorDescription: String? {
            switch self {
            case .unavailable: "iCloud n'est pas disponible sur cet appareil."
            case .unknownHousehold: "Ce foyer est introuvable."
            case .notOwner: "Seul le créateur du foyer peut gérer les invitations."
            }
        }
    }

    // MARK: - Évènements du moteur

    private func handle(_ event: CKSyncEngine.Event, engine: CKSyncEngine) async {
        let scope: SyncScope = engine === sharedEngine ? .sharedCloud : .privateCloud
        switch event {
        case .stateUpdate(let update):
            saveState(update.stateSerialization, scope: scope)

        case .accountChange(let change):
            switch change.changeType {
            case .signIn:
                status = .available
            case .signOut, .switchAccounts:
                detachCloudData()
                await refreshAccountStatus()
            @unknown default:
                break
            }

        case .fetchedDatabaseChanges(let changes):
            for deletion in changes.deletions {
                guard let id = Self.householdID(from: deletion.zoneID) else { continue }
                knownZones[id] = nil
                if store.model(Household.self, id: id) != nil {
                    // Foyer supprimé par son créateur ou partage arrêté.
                    store.deleteHousehold(id, propagate: false)
                }
            }

        case .fetchedRecordZoneChanges(let changes):
            for modification in changes.modifications {
                apply(modification.record, scope: scope)
            }
            for deletion in changes.deletions {
                deleteLocal(recordID: deletion.recordID, type: deletion.recordType)
            }
            saveAndReload()

        case .sentRecordZoneChanges(let sent):
            for record in sent.savedRecords {
                storeSystemFields(of: record)
            }
            var retry: [CKSyncEngine.PendingRecordZoneChange] = []
            var zonesToCreate: [CKRecordZone] = []
            for failure in sent.failedRecordSaves {
                let record = failure.record
                switch failure.error.code {
                case .serverRecordChanged:
                    if let server = failure.error.serverRecord, resolveConflict(local: record, server: server) == .local {
                        retry.append(.saveRecord(record.recordID))
                    }
                case .zoneNotFound:
                    zonesToCreate.append(CKRecordZone(zoneID: record.recordID.zoneID))
                    retry.append(.saveRecord(record.recordID))
                case .unknownItem:
                    clearSystemFields(recordID: record.recordID)
                    retry.append(.saveRecord(record.recordID))
                case .networkFailure, .networkUnavailable, .zoneBusy, .serviceUnavailable, .requestRateLimited, .notAuthenticated, .operationCancelled:
                    // Réessayé automatiquement par le moteur.
                    break
                default:
                    lastErrorMessage = Self.describe(failure.error)
                }
            }
            if !zonesToCreate.isEmpty { engine.state.add(pendingDatabaseChanges: zonesToCreate.map { .saveZone($0) }) }
            if !retry.isEmpty { engine.state.add(pendingRecordZoneChanges: retry) }
            saveAndReload()

        case .didFetchChanges, .didSendChanges:
            lastSyncDate = Date()

        case .sentDatabaseChanges, .willFetchChanges, .willFetchRecordZoneChanges, .didFetchRecordZoneChanges, .willSendChanges:
            break

        @unknown default:
            break
        }
    }

    private func nextBatch(_ context: CKSyncEngine.SendChangesContext, engine: CKSyncEngine) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let pending = engine.state.pendingRecordZoneChanges.filter { context.options.scope.contains($0) }
        var toSave: [CKRecord] = []
        var toDelete: [CKRecord.ID] = []
        var obsolete: [CKSyncEngine.PendingRecordZoneChange] = []
        for change in pending.prefix(250) {
            switch change {
            case .saveRecord(let id):
                if let record = makeRecord(for: id) {
                    toSave.append(record)
                } else {
                    obsolete.append(change)
                }
            case .deleteRecord(let id):
                toDelete.append(id)
            @unknown default:
                break
            }
        }
        if !obsolete.isEmpty { engine.state.remove(pendingRecordZoneChanges: obsolete) }
        guard !toSave.isEmpty || !toDelete.isEmpty else { return nil }
        return CKSyncEngine.RecordZoneChangeBatch(recordsToSave: toSave, recordIDsToDelete: toDelete, atomicByZone: false)
    }

    // MARK: - Correspondance enregistrements ↔ modèles

    private func makeRecord(for recordID: CKRecord.ID) -> CKRecord? {
        guard let id = UUID(uuidString: recordID.recordName) else { return nil }
        if let model = store.model(Household.self, id: id) {
            return RecordMapper.record(for: model, recordID: recordID)
        }
        if let model = store.model(Room.self, id: id) {
            return RecordMapper.record(for: model, recordID: recordID)
        }
        if let model = store.model(CleaningItem.self, id: id) {
            return RecordMapper.record(for: model, recordID: recordID)
        }
        if let model = store.model(CleaningLog.self, id: id) {
            return RecordMapper.record(for: model, recordID: recordID)
        }
        if let model = store.model(Member.self, id: id) {
            return RecordMapper.record(for: model, recordID: recordID)
        }
        return nil
    }

    private func localModel(for id: UUID) -> (any SyncedModel)? {
        if let m = store.model(Household.self, id: id) { return m }
        if let m = store.model(Room.self, id: id) { return m }
        if let m = store.model(CleaningItem.self, id: id) { return m }
        if let m = store.model(CleaningLog.self, id: id) { return m }
        if let m = store.model(Member.self, id: id) { return m }
        return nil
    }

    /// Applique un enregistrement reçu, sauf si la version locale (non
    /// encore envoyée) est plus récente.
    private func apply(_ record: CKRecord, scope: SyncScope) {
        guard let id = UUID(uuidString: record.recordID.recordName),
              let householdID = Self.householdID(from: record.recordID.zoneID),
              let kind = RecordKind(rawValue: record.recordType) else { return }

        if let local = localModel(for: id) {
            let localVersion = RecordVersion(modifiedAt: local.modifiedAt, deviceID: local.modifiedBy)
            let serverVersion = RecordMapper.version(of: record)
            // Modification locale plus récente, pas encore envoyée : on la garde.
            if local.modifiedAt > serverVersion.modifiedAt,
               ConflictResolver.resolve(local: localVersion, server: serverVersion) == .local {
                local.systemFields = RecordMapper.archiveSystemFields(of: record)
                return
            }
        }

        let context = store.context
        switch kind {
        case .household:
            let model = store.model(Household.self, id: id) ?? {
                let created = Household(id: id, name: "", mode: .family)
                context.insert(created)
                return created
            }()
            RecordMapper.apply(record, to: model)
            model.syncScope = scope
            model.zoneOwnerName = scope == .sharedCloud ? record.recordID.zoneID.ownerName : nil
            knownZones[id] = (scope, record.recordID.zoneID)
        case .room:
            let model = store.model(Room.self, id: id) ?? {
                let created = Room(id: id, householdID: householdID, name: "", symbol: "house", color: .sage, sortOrder: 0)
                context.insert(created)
                return created
            }()
            RecordMapper.apply(record, to: model)
            model.householdID = householdID
        case .item:
            let model = store.model(CleaningItem.self, id: id) ?? {
                let created = CleaningItem(id: id, householdID: householdID, roomID: UUID(), name: "")
                context.insert(created)
                return created
            }()
            RecordMapper.apply(record, to: model)
            model.householdID = householdID
        case .log:
            let model = store.model(CleaningLog.self, id: id) ?? {
                let created = CleaningLog(id: id, householdID: householdID, record: CleaningLogRecord(taskID: UUID(), roomID: UUID(), taskName: "", roomName: "", cleanedAt: Date(), recordedAt: Date()))
                context.insert(created)
                return created
            }()
            RecordMapper.apply(record, to: model)
            model.householdID = householdID
        case .member:
            let model = store.model(Member.self, id: id) ?? {
                let created = Member(id: id, householdID: householdID, displayName: "", color: .ocean, role: .member, sortOrder: 0)
                context.insert(created)
                return created
            }()
            RecordMapper.apply(record, to: model)
            model.householdID = householdID
        }
    }

    /// Résout un conflit signalé par le serveur. Si la version locale gagne,
    /// elle repart avec l'étiquette du serveur ; sinon le serveur est appliqué.
    private func resolveConflict(local: CKRecord, server: CKRecord) -> ConflictResolver.Winner {
        let winner = ConflictResolver.resolve(local: RecordMapper.version(of: local), server: RecordMapper.version(of: server))
        guard let id = UUID(uuidString: server.recordID.recordName), let model = localModel(for: id) else { return .server }
        switch winner {
        case .local:
            model.systemFields = RecordMapper.archiveSystemFields(of: server)
        case .server:
            let scope: SyncScope = server.recordID.zoneID.ownerName == CKCurrentUserDefaultName ? .privateCloud : .sharedCloud
            apply(server, scope: scope)
            model.systemFields = RecordMapper.archiveSystemFields(of: server)
        }
        return winner
    }

    private func deleteLocal(recordID: CKRecord.ID, type: CKRecord.RecordType) {
        guard let id = UUID(uuidString: recordID.recordName) else { return }
        let context = store.context
        switch RecordKind(rawValue: type) {
        case .household:
            store.deleteHousehold(id, propagate: false)
        case .room:
            if let m = store.model(Room.self, id: id) { context.delete(m) }
        case .item:
            if let m = store.model(CleaningItem.self, id: id) { context.delete(m) }
        case .log:
            if let m = store.model(CleaningLog.self, id: id) { context.delete(m) }
        case .member:
            if let m = store.model(Member.self, id: id) { context.delete(m) }
        case nil:
            break
        }
    }

    private func storeSystemFields(of record: CKRecord) {
        guard let id = UUID(uuidString: record.recordID.recordName), let model = localModel(for: id) else { return }
        model.systemFields = RecordMapper.archiveSystemFields(of: record)
    }

    private func clearSystemFields(recordID: CKRecord.ID) {
        guard let id = UUID(uuidString: recordID.recordName), let model = localModel(for: id) else { return }
        model.systemFields = nil
    }

    /// Déconnexion iCloud : les foyers rejoints disparaissent de l'appareil,
    /// les foyers créés ici redeviennent locaux (aucune donnée perdue).
    private func detachCloudData() {
        let households = (try? store.context.fetch(FetchDescriptor<Household>())) ?? []
        for household in households {
            switch household.syncScope {
            case .sharedCloud:
                store.deleteHousehold(household.id, propagate: false)
            case .privateCloud:
                household.syncScope = .local
                household.systemFields = nil
            case .local:
                break
            }
        }
        knownZones.removeAll()
        for scope in [SyncScope.privateCloud, .sharedCloud] { deleteState(scope) }
        saveAndReload()
    }

    private func saveAndReload() {
        do {
            if store.context.hasChanges { try store.context.save() }
        } catch {
            lastErrorMessage = "Données reçues non enregistrées : \(error.localizedDescription)"
        }
        store.reload()
    }

    // MARK: - État du moteur

    private func stateURL(_ scope: SyncScope) -> URL {
        let base = URL.applicationSupportDirectory.appending(path: "Sync", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appending(path: "\(scope.rawValue).state.json")
    }

    private func loadState(_ scope: SyncScope) -> CKSyncEngine.State.Serialization? {
        guard let data = try? Data(contentsOf: stateURL(scope)) else { return nil }
        return try? JSONDecoder().decode(CKSyncEngine.State.Serialization.self, from: data)
    }

    private func saveState(_ state: CKSyncEngine.State.Serialization, scope: SyncScope) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        try? data.write(to: stateURL(scope), options: .atomic)
    }

    private func deleteState(_ scope: SyncScope) {
        try? FileManager.default.removeItem(at: stateURL(scope))
    }

    static func describe(_ error: any Error) -> String {
        guard let ck = error as? CKError else { return error.localizedDescription }
        switch ck.code {
        case .networkUnavailable, .networkFailure: return "Pas de connexion : les changements seront envoyés dès le retour du réseau."
        case .notAuthenticated: return "Connectez-vous à iCloud dans les Réglages pour synchroniser."
        case .quotaExceeded: return "Votre stockage iCloud est plein."
        case .permissionFailure: return "Vous n'avez pas l'autorisation de modifier ce foyer."
        case .participantMayNeedVerification: return "Ouvrez l'invitation depuis l'app Messages ou Mail pour confirmer votre identité."
        default: return ck.localizedDescription
        }
    }
}
