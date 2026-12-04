import Foundation
import HomeFlowCore
import WidgetKit

/// Publie un résumé JSON pour les widgets dans le conteneur du groupe d'apps.
enum WidgetSnapshotWriter {
    static var fileURL: URL? {
        guard let group = AppConfiguration.appGroupIdentifier,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else { return nil }
        return container.appending(path: WidgetSnapshot.fileName)
    }

    @MainActor
    static func write(_ snapshot: HomeSnapshot?) {
        guard let url = fileURL else { return }
        guard let snapshot else {
            try? FileManager.default.removeItem(at: url)
            WidgetCenter.shared.reloadAllTimelines()
            return
        }
        let relevant = snapshot.orderedItems.filter { $0.status != .disabled && $0.status != .noDueDate && snapshot.isMine($0) }
        let items = relevant.prefix(12).map { item in
            WidgetSnapshot.Item(
                id: item.id, name: item.name, roomName: item.roomName, roomSymbol: item.roomSymbol,
                roomColor: item.roomColor.rawValue, dueAt: item.dueDate, status: item.status,
                responsibleName: item.responsibleName
            )
        }
        let progress = snapshot.progress
        let widget = WidgetSnapshot(
            generatedAt: snapshot.generatedAt,
            householdName: snapshot.household.name,
            isFamilyMode: snapshot.isFamily,
            doneToday: progress.done,
            remainingToday: progress.remaining,
            overdueCount: snapshot.overdue.count,
            items: Array(items)
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(widget) else { return }
        try? data.write(to: url, options: .atomic)
        WidgetCenter.shared.reloadAllTimelines()
    }
}
