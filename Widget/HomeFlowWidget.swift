import HomeFlowCore
import SwiftUI
import WidgetKit

/// Lecture du résumé publié par l'app (groupe d'apps).
enum SnapshotReader {
    static func load() -> WidgetSnapshot? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "HFAppGroup") as? String, !group.isEmpty,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group),
              let data = try? Data(contentsOf: container.appending(path: WidgetSnapshot.fileName)) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(WidgetSnapshot.self, from: data)
    }
}

struct HomeFlowEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
}

struct HomeFlowProvider: TimelineProvider {
    func placeholder(in context: Context) -> HomeFlowEntry {
        HomeFlowEntry(date: .now, snapshot: .placeholder)
    }

    func getSnapshot(in context: Context, completion: @escaping (HomeFlowEntry) -> Void) {
        completion(HomeFlowEntry(date: .now, snapshot: context.isPreview ? .placeholder : SnapshotReader.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<HomeFlowEntry>) -> Void) {
        let entry = HomeFlowEntry(date: .now, snapshot: SnapshotReader.load())
        // L'app recharge le widget à chaque changement ; on se rafraîchit
        // aussi après minuit, quand les statuts changent de jour.
        let calendar = Calendar.current
        let midnight = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: .now)) ?? .now.addingTimeInterval(3_600)
        let next = min(midnight.addingTimeInterval(60), Date.now.addingTimeInterval(3 * 3_600))
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct HomeFlowWidgetView: View {
    @Environment(\.widgetFamily) private var family
    var entry: HomeFlowEntry

    var body: some View {
        if let snapshot = entry.snapshot {
            switch family {
            case .systemSmall: small(snapshot)
            case .accessoryCircular: circular(snapshot)
            case .accessoryRectangular: rectangular(snapshot)
            default: list(snapshot, limit: family == .systemLarge ? 7 : 3)
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "house").font(.title2)
                Text("Ouvrez HomeFlow pour commencer").font(.caption).multilineTextAlignment(.center)
            }
            .foregroundStyle(.secondary)
        }
    }

    private func small(_ s: WidgetSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                ZStack {
                    Circle().stroke(Color.green.opacity(0.2), lineWidth: 6)
                    Circle().trim(from: 0, to: max(0.001, s.progress)).stroke(Color.green, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90))
                }
                .frame(width: 40, height: 40)
                Spacer()
                if s.overdueCount > 0 {
                    Text("\(s.overdueCount)").font(.caption.weight(.bold)).foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 2).background(.red, in: .capsule)
                }
            }
            Spacer(minLength: 0)
            Text("\(s.remainingToday)").font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
            Text(s.remainingToday > 1 ? "tâches aujourd'hui" : "tâche aujourd'hui").font(.caption).foregroundStyle(.secondary)
            if let next = s.items.first {
                Text(next.name).font(.caption.weight(.semibold)).lineLimit(1)
            }
        }
        .widgetURL(URL(string: "homeflow://today"))
    }

    private func list(_ s: WidgetSnapshot, limit: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(s.householdName).font(.headline).lineLimit(1)
                Spacer()
                Text("\(s.doneToday)/\(s.doneToday + s.remainingToday)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            if s.items.isEmpty {
                Spacer()
                Label("Tout est à jour", systemImage: "sparkles").foregroundStyle(.secondary)
                Spacer()
            } else {
                ForEach(s.items.prefix(limit)) { item in
                    Link(destination: URL(string: "homeflow://item/\(item.id.uuidString)")!) {
                        HStack(spacing: 8) {
                            Circle().fill(color(item.status)).frame(width: 8, height: 8)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(item.name).font(.subheadline.weight(.medium)).lineLimit(1)
                                Text(subtitle(item, family: s.isFamilyMode)).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Text(dueText(item)).font(.caption2.weight(.semibold)).foregroundStyle(color(item.status))
                        }
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func circular(_ s: WidgetSnapshot) -> some View {
        Gauge(value: s.progress) {
            Image(systemName: "house")
        } currentValueLabel: {
            Text("\(s.remainingToday)")
        }
        .gaugeStyle(.accessoryCircularCapacity)
    }

    private func rectangular(_ s: WidgetSnapshot) -> some View {
        VStack(alignment: .leading) {
            Text("\(s.remainingToday) à faire · \(s.overdueCount) en retard").font(.headline)
            ForEach(s.items.prefix(2)) { Text($0.name).font(.caption).lineLimit(1) }
        }
    }

    private func subtitle(_ item: WidgetSnapshot.Item, family: Bool) -> String {
        if family, let name = item.responsibleName { return "\(item.roomName) · \(name)" }
        return item.roomName
    }

    private func dueText(_ item: WidgetSnapshot.Item) -> String {
        switch item.status {
        case .overdue: "Retard"
        case .dueToday: "Auj."
        case .snoozed: "Reporté"
        default: RelativeDueFormatter().dueText(item.dueAt, now: .now)
        }
    }

    private func color(_ status: TaskStatus) -> Color {
        switch status {
        case .overdue: .red
        case .dueToday, .soon: .orange
        case .snoozed: .indigo
        case .upToDate: .green
        case .noDueDate, .disabled: .gray
        }
    }
}

struct HomeFlowTodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "HomeFlowToday", provider: HomeFlowProvider()) { entry in
            HomeFlowWidgetView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Ménage du jour")
        .description("Tâches du jour, retards et responsables.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryCircular, .accessoryRectangular])
    }
}

@main
struct HomeFlowWidgetBundle: WidgetBundle {
    var body: some Widget {
        HomeFlowTodayWidget()
    }
}
