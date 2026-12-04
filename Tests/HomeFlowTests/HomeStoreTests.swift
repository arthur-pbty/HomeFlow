import Foundation
import HomeFlowCore
import SwiftData
import Testing
@testable import HomeFlow

/// Tests d'intégration : SwiftData en mémoire + HomeStore + moteur métier.
@MainActor
@Suite("HomeStore (persistance réelle)", .serialized)
struct HomeStoreTests {
    final class Clock {
        var now: Date
        init(_ now: Date) { self.now = now }
    }

    let clock: Clock
    let store: HomeStore
    let container: ModelContainer
    var calendar: Calendar

    init() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        self.calendar = calendar
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 10))!
        let clock = Clock(start)
        self.clock = clock
        container = try PersistenceController.makeContainer(inMemory: true)
        let defaults = UserDefaults(suiteName: "HomeStoreTests-\(UUID().uuidString)")!
        store = HomeStore(
            context: container.mainContext,
            preferences: DevicePreferences(defaults: defaults),
            calendar: { calendar },
            clock: { clock.now }
        )
    }

    func day(_ d: Int, _ h: Int = 10) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h))!
    }

    @discardableResult
    func makeShower(mode: HouseholdMode = .solo, members: [String] = []) -> (room: UUID, item: UUID) {
        store.createHousehold(name: "Maison", mode: mode, ownerName: members.first, additionalMembers: Array(members.dropFirst()))
        let room = store.addRoom(name: "Salle de bain", symbol: "shower", color: .ocean)!
        var draft = store.newDraft(roomID: room)
        draft.name = "Douche"
        draft.frequency = .days(7)
        draft.lastCleaned = .today
        if mode == .family {
            draft.assignmentMode = .rotation
            draft.rotationOrder = store.snapshot!.members.map(\.id)
        }
        let item = store.addItem(draft)!
        return (room, item)
    }

    @Test("Création d'un logement, d'une pièce et d'un élément")
    func createEverything() {
        let ids = makeShower()
        let snapshot = store.snapshot!
        #expect(snapshot.household.name == "Maison")
        #expect(snapshot.rooms.map(\.name) == ["Salle de bain"])
        let item = snapshot.items[ids.item]!
        #expect(item.name == "Douche")
        #expect(calendar.component(.day, from: item.evaluation.schedule.dueDate!) == 10)
        #expect(item.status == .upToDate)
    }

    @Test("Exemple de la douche : nettoyée le 5 → échéance le 12")
    func showerExample() {
        let ids = makeShower()
        clock.now = day(5)
        store.markCleaned(ids.item)
        let item = store.snapshot!.items[ids.item]!
        #expect(calendar.component(.day, from: item.evaluation.schedule.dueDate!) == 12)
        #expect(store.snapshot!.logs.count == 1)
        #expect(item.evaluation.cleanedToday)
    }

    @Test("Annuler un nettoyage restaure l'échéance précédente")
    func undo() {
        let ids = makeShower()
        clock.now = day(5)
        let log = store.markCleaned(ids.item)!
        store.deleteLog(log)
        let item = store.snapshot!.items[ids.item]!
        #expect(calendar.component(.day, from: item.evaluation.schedule.dueDate!) == 10)
        #expect(store.snapshot!.logs.isEmpty)
    }

    @Test("Un report ne crée aucun nettoyage")
    func snoozeIsNotACleaning() {
        let ids = makeShower()
        clock.now = day(11)
        store.reload() // l'app recharge au changement de jour
        #expect(store.snapshot!.items[ids.item]!.status == .overdue)
        store.snooze(ids.item, option: .tomorrow)
        let item = store.snapshot!.items[ids.item]!
        #expect(item.status == .snoozed)
        #expect(store.snapshot!.logs.isEmpty)
        #expect(calendar.component(.day, from: item.evaluation.schedule.dueDate!) == 10)
        // Nettoyer annule le report.
        store.markCleaned(ids.item)
        #expect(store.snapshot!.items[ids.item]!.evaluation.schedule.activeSnooze == nil)
    }

    @Test("Corriger la date d'un nettoyage")
    func correctLog() {
        let ids = makeShower()
        clock.now = day(8)
        let log = store.markCleaned(ids.item)!
        store.updateLog(log, cleanedAt: day(6), note: "Joints aussi", performedBy: nil)
        let snapshot = store.snapshot!
        #expect(calendar.component(.day, from: snapshot.items[ids.item]!.evaluation.schedule.dueDate!) == 13)
        #expect(snapshot.logs.first?.note == "Joints aussi")
    }

    @Test("Supprimer une pièce supprime ses éléments mais garde l'historique")
    func deleteRoom() {
        let ids = makeShower()
        store.markCleaned(ids.item)
        store.deleteRoom(ids.room)
        let snapshot = store.snapshot!
        #expect(snapshot.rooms.isEmpty)
        #expect(snapshot.items.isEmpty)
        #expect(snapshot.logs.count == 1)
        #expect(snapshot.logs.first?.roomName == "Salle de bain")
    }

    @Test("Modifier la fréquence recalcule l'échéance")
    func changeFrequency() {
        let ids = makeShower()
        var draft = store.draft(for: ids.item)!
        draft.frequency = .days(3)
        store.updateItem(ids.item, with: draft)
        #expect(calendar.component(.day, from: store.snapshot!.items[ids.item]!.evaluation.schedule.dueDate!) == 6)
    }

    @Test("Ajout d'une pièce avec plusieurs éléments en une fois")
    func roomFromTemplate() {
        store.createHousehold(name: "Maison", mode: .solo, ownerName: "Arthur")
        let template = RoomTemplateLibrary.template(id: "kitchen")!
        let drafts = template.suggestions.prefix(4).map { suggestion -> ItemDraft in
            var draft = store.newDraft(roomID: UUID(), kind: suggestion.kind)
            draft.name = suggestion.name
            draft.frequency = suggestion.frequency
            draft.lastCleaned = .yesterday
            return draft
        }
        let room = store.addRoom(from: template, name: template.name, symbol: template.systemImage, color: template.color, items: Array(drafts))!
        #expect(store.snapshot!.items(in: room).count == 4)
        #expect(store.snapshot!.room(room)?.templateID == "kitchen")
    }

    @Test("Mode famille : la rotation avance après chaque nettoyage")
    func familyRotation() {
        let ids = makeShower(mode: .family, members: ["Arthur", "Alice", "Bob"])
        let members = store.snapshot!.members
        #expect(members.map(\.name) == ["Arthur", "Alice", "Bob"])
        #expect(store.snapshot!.items[ids.item]!.responsibleName == "Arthur")

        clock.now = day(10)
        store.markCleaned(ids.item)
        #expect(store.snapshot!.items[ids.item]!.responsibleName == "Alice")
        #expect(store.snapshot!.logs.first?.performedBy == members[0].id) // appareil d'Arthur

        // Un report ne fait pas tourner la rotation.
        store.snooze(ids.item, option: .tomorrow)
        #expect(store.snapshot!.items[ids.item]!.responsibleName == "Alice")

        clock.now = day(17)
        store.markCleaned(ids.item, by: members[1].id)
        #expect(store.snapshot!.items[ids.item]!.responsibleName == "Bob")
    }

    @Test("Mode famille : membre désactivé sauté, membre supprimé retiré")
    func memberLifecycle() {
        let ids = makeShower(mode: .family, members: ["Arthur", "Alice", "Bob"])
        let alice = store.snapshot!.members[1].id
        clock.now = day(10)
        store.markCleaned(ids.item)
        store.setMemberActive(alice, false)
        #expect(store.snapshot!.items[ids.item]!.responsibleName == "Bob")
        store.setMemberActive(alice, true)
        store.deleteMember(alice)
        #expect(store.snapshot!.members.count == 2)
        #expect(!store.snapshot!.items[ids.item]!.definition.rotationOrder.contains(alice))
        #expect(store.snapshot!.items[ids.item]!.responsibleName == "Bob")
    }

    @Test("Désigner le prochain responsable manuellement")
    func manualNext() {
        let ids = makeShower(mode: .family, members: ["Arthur", "Alice", "Bob"])
        let bob = store.snapshot!.members[2].id
        store.setNextResponsible(ids.item, member: bob)
        #expect(store.snapshot!.items[ids.item]!.responsibleName == "Bob")
    }

    @Test("Plusieurs foyers indépendants")
    func multipleHouseholds() {
        makeShower()
        let second = store.createHousehold(name: "Chalet", mode: .solo, ownerName: nil)
        #expect(store.households.count == 2)
        #expect(store.snapshot!.household.id == second)
        #expect(store.snapshot!.rooms.isEmpty)
        store.switchHousehold(to: store.households[0].id)
        #expect(store.snapshot!.rooms.count == 1)
    }

    @Test("Export JSON complet")
    func export() throws {
        let ids = makeShower()
        store.markCleaned(ids.item, note: "Vinaigre blanc")
        let export = try HouseholdExport.decode(store.exportData())
        #expect(export.items.first?.name == "Douche")
        #expect(export.history.first?.note == "Vinaigre blanc")
    }

    @Test("Les changements sont signalés à la synchronisation")
    func syncHooks() {
        var saved: [RecordRef] = []
        var deleted: [RecordRef] = []
        store.onRecordsChanged = { s, d in saved += s; deleted += d }
        let ids = makeShower()
        store.markCleaned(ids.item)
        store.deleteItem(ids.item)
        #expect(saved.contains { $0.kind == .log })
        #expect(saved.contains { $0.kind == .item && $0.id == ids.item })
        #expect(deleted.contains { $0.kind == .item && $0.id == ids.item })
    }
}
