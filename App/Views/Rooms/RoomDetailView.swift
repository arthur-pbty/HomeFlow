import HomeFlowCore
import SwiftUI

/// Détail d'une pièce : éléments, état, historique.
struct RoomDetailView: View {
    @Environment(HomeStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var roomID: UUID

    @State private var showEditor = false
    @State private var newItemKind: ItemKind?
    @State private var showSuggestions = false
    @State private var showHistory = false
    @State private var confirmDelete = false

    var body: some View {
        Group {
            if let snapshot = store.snapshot, let room = snapshot.room(roomID) {
                content(snapshot, room)
            } else {
                ContentUnavailableView("Pièce supprimée", systemImage: "trash")
            }
        }
        .background(Color(.systemGroupedBackground))
    }

    private func content(_ snapshot: HomeSnapshot, _ room: HomeSnapshot.RoomInfo) -> some View {
        let items = snapshot.items(in: roomID)
        let active = items.filter { $0.status != .disabled }
        let toDo = active.filter { $0.status.needsAction || $0.status == .snoozed }
        let later = active.filter { !($0.status.needsAction || $0.status == .snoozed) }
        let disabled = items.filter { $0.status == .disabled }

        return ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 14) {
                    RoomIcon(symbol: room.symbol, color: room.color, size: 56)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(room.name).font(.title.weight(.bold)).fontDesign(.rounded)
                        HStack(spacing: 12) {
                            Label("\(room.overdueCount) en retard", systemImage: "exclamationmark.circle").foregroundStyle(room.overdueCount > 0 ? .red : .secondary)
                            Label("\(room.soonCount + room.dueTodayCount) bientôt", systemImage: "clock").foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                    }
                }
                .padding(.top, 8)

                if items.isEmpty {
                    ContentUnavailableView {
                        Label("Aucun élément", systemImage: "sparkles")
                    } description: {
                        Text("Ajoutez les objets et tâches de cette pièce, ou partez des suggestions.")
                    } actions: {
                        Button("Voir les suggestions") { showSuggestions = true }.buttonStyle(.borderedProminent)
                        Button("Élément personnalisé") { newItemKind = .object }
                    }
                    .card()
                }
                if !toDo.isEmpty { section("À faire", toDo) }
                if !later.isEmpty { section("Plus tard", later) }
                if !disabled.isEmpty { section("Désactivés", disabled) }

                let history = snapshot.logs(forRoom: roomID)
                if !history.isEmpty {
                    Button { showHistory = true } label: {
                        HStack {
                            Label("Historique de la pièce", systemImage: "clock.arrow.circlepath")
                            Spacer()
                            Text("\(history.count)").foregroundStyle(.secondary)
                            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                        }
                        .padding(16)
                        .card()
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Metrics.gutter)
            .padding(.bottom, 32)
        }
        .navigationTitle(room.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Élément à nettoyer", systemImage: "sparkles") { newItemKind = .object }
                    Button("Tâche générale", systemImage: "checklist") { newItemKind = .task }
                    Button("Suggestions pour cette pièce", systemImage: "wand.and.stars") { showSuggestions = true }
                } label: {
                    Label("Ajouter", systemImage: "plus")
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Modifier la pièce", systemImage: "pencil") { showEditor = true }
                    Button("Historique", systemImage: "clock.arrow.circlepath") { showHistory = true }
                    if snapshot.canManage {
                        Divider()
                        Button("Supprimer la pièce", systemImage: "trash", role: .destructive) { confirmDelete = true }
                    }
                } label: {
                    Label("Options", systemImage: "ellipsis")
                }
                .confirmationDialog("Supprimer « \(room.name) » ?", isPresented: $confirmDelete, titleVisibility: .visible) {
                    Button("Supprimer la pièce et ses \(items.count) éléments", role: .destructive) {
                        store.deleteRoom(roomID)
                        dismiss()
                    }
                } message: {
                    Text("L'historique des nettoyages est conservé.")
                }
            }
        }
        .sheet(isPresented: $showEditor) { RoomEditorSheet(roomID: roomID) }
        .sheet(item: $newItemKind) { kind in
            ItemEditorView(mode: .create(store.newDraft(roomID: roomID, kind: kind)))
        }
        .sheet(isPresented: $showSuggestions) { SuggestionsSheet(roomID: roomID) }
        .sheet(isPresented: $showHistory) {
            NavigationStack { HistoryListView(filter: .room(roomID), title: room.name) }
        }
    }

    private func section(_ title: String, _ items: [HomeSnapshot.ItemInfo]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: title, count: items.count)
            LazyVStack(spacing: 8) {
                ForEach(items) { ItemRow(item: $0, showRoom: false) }
            }
        }
    }
}
