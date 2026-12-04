import HomeFlowCore
import SwiftUI

/// Grille des pièces.
struct RoomsView: View {
    @Environment(HomeStore.self) private var store
    @State private var showNewRoom = false
    @State private var showReorder = false

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 12)]

    var body: some View {
        NavigationStack {
            ScrollView {
                if let snapshot = store.snapshot {
                    if snapshot.rooms.isEmpty {
                        ContentUnavailableView {
                            Label("Aucune pièce", systemImage: "square.grid.2x2")
                        } description: {
                            Text("Ajoutez votre cuisine, votre salle de bain… HomeFlow propose les éléments courants de chaque pièce.")
                        } actions: {
                            Button("Ajouter une pièce") { showNewRoom = true }.buttonStyle(.borderedProminent)
                        }
                        .padding(.top, 60)
                    } else {
                        LazyVGrid(columns: columns, spacing: 12) {
                            ForEach(snapshot.rooms) { room in
                                NavigationLink(value: RoomRoute(id: room.id)) {
                                    RoomCard(room: room)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(Metrics.gutter)
                    }
                }
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Pièces")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Réorganiser", systemImage: "arrow.up.arrow.down") { showReorder = true }
                        .disabled((store.snapshot?.rooms.count ?? 0) < 2)
                }
                ToolbarSpacer(.fixed, placement: .topBarTrailing)
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Ajouter une pièce", systemImage: "plus") { showNewRoom = true }
                }
            }
            .navigationDestination(for: RoomRoute.self) { RoomDetailView(roomID: $0.id) }
            .navigationDestination(for: ItemRoute.self) { ItemDetailView(itemID: $0.id) }
            .sheet(isPresented: $showNewRoom) { NewRoomFlow() }
            .sheet(isPresented: $showReorder) { ReorderRoomsSheet() }
        }
    }
}

/// Carte de pièce : icône, couleur, nom et état d'entretien.
struct RoomCard: View {
    var room: HomeSnapshot.RoomInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top) {
                RoomIcon(symbol: room.symbol, color: room.color, size: 44)
                Spacer()
                if room.overdueCount > 0 {
                    Text("\(room.overdueCount)")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background(.red, in: .capsule)
                        .accessibilityLabel("\(room.overdueCount) en retard")
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(room.name).font(.headline).lineLimit(1)
                StatusBadge(status: room.dominantStatus, text: summary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
    }

    private var summary: String {
        if room.activeCount == 0 { return room.itemIDs.isEmpty ? "Vide" : "Désactivée" }
        if room.overdueCount > 0 { return room.overdueCount > 1 ? "\(room.overdueCount) en retard" : "1 en retard" }
        if room.dueTodayCount > 0 { return "\(room.dueTodayCount) aujourd'hui" }
        if room.soonCount > 0 { return "\(room.soonCount) bientôt" }
        return "À jour"
    }
}

/// Réorganisation de l'ordre des pièces.
struct ReorderRoomsSheet: View {
    @Environment(HomeStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var rooms: [HomeSnapshot.RoomInfo] = []

    var body: some View {
        NavigationStack {
            List {
                ForEach(rooms) { room in
                    Label { Text(room.name) } icon: { RoomIcon(symbol: room.symbol, color: room.color, size: 30) }
                }
                .onMove { rooms.move(fromOffsets: $0, toOffset: $1) }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Ordre des pièces")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler", systemImage: "xmark", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("OK", systemImage: "checkmark") {
                        store.reorderRooms(rooms.map(\.id))
                        dismiss()
                    }
                }
            }
            .onAppear { rooms = store.snapshot?.rooms ?? [] }
        }
    }
}
