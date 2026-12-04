import Charts
import HomeFlowCore
import SwiftUI

/// Onglet Historique : journal des nettoyages et statistiques.
struct HistoryView: View {
    @State private var tab = 0

    var body: some View {
        NavigationStack {
            Group {
                if tab == 0 {
                    HistoryListView(filter: .all, title: nil)
                } else {
                    StatisticsView()
                }
            }
            .navigationTitle("Historique")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("Affichage", selection: $tab) {
                        Text("Journal").tag(0)
                        Text("Statistiques").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 240)
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

/// Journal des nettoyages, groupé par jour.
struct HistoryListView: View {
    enum Filter: Hashable {
        case all
        case room(UUID)
        case member(UUID)
    }

    @Environment(HomeStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var filter: Filter
    var title: String?

    @State private var memberFilter: UUID?
    @State private var roomFilter: UUID?
    @State private var editingLog: CleaningLogRecord?

    var body: some View {
        if let snapshot = store.snapshot {
            let logs = filtered(snapshot)
            let days = Dictionary(grouping: logs) { Calendar.current.startOfDay(for: $0.cleanedAt) }
            let sortedDays = days.keys.sorted(by: >)
            List {
                if filter == .all {
                    filterBar(snapshot)
                }
                if logs.isEmpty {
                    ContentUnavailableView("Aucun nettoyage", systemImage: "clock", description: Text("Les nettoyages enregistrés apparaîtront ici."))
                }
                ForEach(sortedDays.prefix(120), id: \.self) { day in
                    Section(Formatters.day(day).capitalized(with: .current)) {
                        ForEach(days[day] ?? []) { log in
                            Button { editingLog = log } label: { LogRow(log: log, snapshot: snapshot) }
                                .buttonStyle(.plain)
                                .swipeActions {
                                    Button("Supprimer", systemImage: "trash", role: .destructive) { store.deleteLog(log.id) }
                                }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(title ?? "Historique")
            .toolbar {
                if title != nil {
                    ToolbarItem(placement: .cancellationAction) { Button("Fermer", systemImage: "xmark") { dismiss() } }
                }
            }
            .sheet(item: $editingLog) { LogEditorSheet(log: $0) }
        }
    }

    private func filtered(_ snapshot: HomeSnapshot) -> [CleaningLogRecord] {
        snapshot.logs.filter { log in
            switch filter {
            case .all: break
            case .room(let id): if log.roomID != id { return false }
            case .member(let id): if log.performedBy != id { return false }
            }
            if let memberFilter, log.performedBy != memberFilter { return false }
            if let roomFilter, log.roomID != roomFilter { return false }
            return true
        }
    }

    @ViewBuilder private func filterBar(_ snapshot: HomeSnapshot) -> some View {
        Section {
            Picker("Pièce", selection: $roomFilter) {
                Text("Toutes les pièces").tag(UUID?.none)
                ForEach(snapshot.rooms) { Text($0.name).tag(UUID?.some($0.id)) }
            }
            if snapshot.isFamily {
                Picker("Membre", selection: $memberFilter) {
                    Text("Tout le monde").tag(UUID?.none)
                    ForEach(snapshot.members) { Text($0.name).tag(UUID?.some($0.id)) }
                }
            }
        }
    }
}

/// Statistiques réelles, sans classement ni comparaison culpabilisante.
struct StatisticsView: View {
    @Environment(HomeStore.self) private var store

    var body: some View {
        if let snapshot = store.snapshot {
            let stats = StatisticsCalculator.compute(
                tasks: snapshot.orderedItems.map { ($0.definition, $0.evaluation) },
                logs: snapshot.logs,
                now: snapshot.generatedAt,
                calendar: Calendar.current
            )
            ScrollView {
                VStack(spacing: 16) {
                    HStack(spacing: 12) {
                        tile("\(stats.cleaningsThisWeek)", "cette semaine", "calendar")
                        tile("\(stats.cleaningsThisMonth)", "ce mois-ci", "calendar.badge.checkmark")
                    }
                    HStack(spacing: 12) {
                        tile("\(Int((stats.upToDateRatio * 100).rounded())) %", "éléments à jour", "checkmark.seal")
                        tile("\(stats.activeTaskCount)", "éléments suivis", "list.bullet")
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        Text("7 derniers jours").font(.headline)
                        Chart(stats.cleaningsLastSevenDays) { day in
                            BarMark(
                                x: .value("Jour", day.day, unit: .day),
                                y: .value("Nettoyages", day.count)
                            )
                            .foregroundStyle(Color.accentColor.gradient)
                            .cornerRadius(6)
                        }
                        .chartXAxis {
                            AxisMarks(values: .stride(by: .day)) { _ in
                                AxisValueLabel(format: .dateTime.weekday(.narrow))
                            }
                        }
                        .frame(height: 160)
                    }
                    .padding(18)
                    .card()

                    ranking("Pièces les plus entretenues (30 jours)", stats.topRooms, empty: "Pas encore de nettoyage ce mois-ci.", symbol: "square.grid.2x2")
                    ranking("Éléments souvent en retard", stats.mostOftenLate, empty: "Aucun retard : bravo !", symbol: "clock.badge.exclamationmark")

                    if snapshot.isFamily {
                        familySection(snapshot, stats)
                    }
                }
                .padding(Metrics.gutter)
            }
            .background(Color(.systemGroupedBackground))
        }
    }

    private func tile(_ value: String, _ label: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol).foregroundStyle(.tint).accessibilityHidden(true)
            Text(value).font(.title.weight(.bold).monospacedDigit()).fontDesign(.rounded)
            Text(label).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .card()
        .accessibilityElement(children: .combine)
    }

    private func ranking(_ title: String, _ rows: [HouseholdStatistics.Count], empty: String, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(title, systemImage: symbol).font(.headline)
            if rows.isEmpty {
                Text(empty).font(.subheadline).foregroundStyle(.secondary)
            }
            ForEach(rows) { row in
                HStack {
                    Text(row.label)
                    Spacer()
                    Text("\(row.value)").monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.subheadline)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .card()
    }

    /// Répartition familiale présentée par ordre alphabétique (aucun classement).
    private func familySection(_ snapshot: HomeSnapshot, _ stats: HouseholdStatistics) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Répartition dans la famille", systemImage: "person.3").font(.headline)
            Text("Qui a contribué et à qui reviennent les tâches. Chacun son rythme !")
                .font(.footnote).foregroundStyle(.secondary)
            ForEach(snapshot.members.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { member in
                NavigationLink(value: FamilyRoute.member(member.id)) {
                    HStack(spacing: 12) {
                        MemberAvatar(member: member, size: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(member.name).font(.subheadline.weight(.medium))
                            Text("\(stats.cleaningsByMember[member.id] ?? 0) nettoyages · \(stats.assignedTasksByMember[member.id] ?? 0) tâches attribuées")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)
            }
            Text("\(stats.sharedTaskCount) tâches communes")
                .font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .card()
        .navigationDestination(for: FamilyRoute.self) { route in
            if case .member(let id) = route { MemberDetailView(memberID: id) }
        }
    }
}
