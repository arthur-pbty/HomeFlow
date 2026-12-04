import HomeFlowCore
import SwiftUI

/// Ligne d'élément : nom, pièce, état, fréquence, responsable et action « Nettoyé ».
struct ItemRow: View {
    @Environment(HomeStore.self) private var store
    @Environment(AppRouter.self) private var router
    var item: HomeSnapshot.ItemInfo
    var showRoom = true

    @State private var showDetailsSheet = false
    @State private var showCustomSnooze = false

    var body: some View {
        HStack(spacing: 12) {
            NavigationLink(value: ItemRoute(id: item.id)) {
                HStack(spacing: 12) {
                    Image(systemName: item.symbol)
                        .font(.body.weight(.medium))
                        .foregroundStyle(item.roomColor.color)
                        .frame(width: 36, height: 36)
                        .background(item.roomColor.color.opacity(0.14), in: .rect(cornerRadius: 10))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.name).font(.body.weight(.medium)).foregroundStyle(.primary).lineLimit(2)
                        HStack(spacing: 6) {
                            StatusBadge(status: item.status, text: statusText)
                            Text("·").foregroundStyle(.tertiary)
                            Text(showRoom ? item.roomName : item.definition.frequency.shortLabel)
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        ResponsibleLabel(item: item)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)

            if item.status != .disabled {
                CleanButton(item: item)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 14)
        .card()
        .contextMenu { actions }
        .sheet(isPresented: $showDetailsSheet) {
            CleanDetailsSheet(item: item)
        }
        .sheet(isPresented: $showCustomSnooze) {
            CustomSnoozeSheet(item: item)
        }
        .accessibilityElement(children: .contain)
    }

    private var statusText: String {
        switch item.status {
        case .snoozed:
            if let date = item.evaluation.schedule.activeSnooze { return "Reporté · \(Formatters.dueText(date)) \(Formatters.time(date))" }
            return "Reporté"
        case .upToDate, .soon, .overdue, .dueToday:
            return Formatters.dueText(item.dueDate)
        default:
            return item.status.label
        }
    }

    @ViewBuilder private var actions: some View {
        Button("Nettoyé maintenant", systemImage: "checkmark.circle") {
            CleanAction.perform(item: item, store: store, router: router)
        }
        Button("Nettoyé… (date, note)", systemImage: "square.and.pencil") { showDetailsSheet = true }
        Menu("Reporter", systemImage: "clock.arrow.circlepath") {
            ForEach(SnoozeOption.quickOptions, id: \.self) { option in
                Button(option.label, systemImage: option.systemImage) { store.snooze(item.id, option: option) }
            }
            Button("Choisir une date…", systemImage: "calendar.badge.clock") { showCustomSnooze = true }
        }
        if item.evaluation.schedule.activeSnooze != nil {
            Button("Annuler le report", systemImage: "arrow.uturn.backward") { store.clearSnooze(item.id) }
        }
    }
}

/// Route de navigation vers la fiche d'un élément.
struct ItemRoute: Hashable {
    var id: UUID
}

/// Route de navigation vers une pièce.
struct RoomRoute: Hashable {
    var id: UUID
}

/// Bouton « Nettoyé » compact.
struct CleanButton: View {
    @Environment(HomeStore.self) private var store
    @Environment(AppRouter.self) private var router
    var item: HomeSnapshot.ItemInfo

    var body: some View {
        Button {
            CleanAction.perform(item: item, store: store, router: router)
        } label: {
            Image(systemName: item.evaluation.cleanedToday ? "checkmark.circle.fill" : "checkmark")
                .font(.body.weight(.semibold))
                .frame(width: 30, height: 30)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        .tint(.green)
        .accessibilityLabel("Nettoyé : \(item.name)")
        .accessibilityHint("Enregistre le nettoyage maintenant et recalcule la prochaine échéance")
    }
}

enum CleanAction {
    @MainActor
    static func perform(item: HomeSnapshot.ItemInfo, store: HomeStore, router: AppRouter, at date: Date? = nil, by member: UUID? = nil, note: String = "") {
        // Garde-fou : un autre membre vient peut-être de le faire.
        guard let logID = store.markCleaned(item.id, at: date, by: member, note: note) else { return }
        Haptics.success()
        let next = store.snapshot?.items[item.id]
        var message = "\(item.name) : nettoyé"
        if let due = next?.evaluation.schedule.dueDate {
            message += " · prochain \(Formatters.dueText(due).lowercased())"
        }
        if let name = next?.responsibleName, item.definition.assignmentMode == .rotation {
            message += " · au tour de \(name)"
        }
        router.undoCandidate = .init(id: UUID(), logID: logID, message: message)
    }
}

/// Saisie détaillée d'un nettoyage : date réelle, auteur, note.
struct CleanDetailsSheet: View {
    @Environment(HomeStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    var item: HomeSnapshot.ItemInfo

    @State private var date = Date()
    @State private var note = ""
    @State private var performer: UUID?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Date du nettoyage", selection: $date, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                }
                if let snapshot = store.snapshot, snapshot.isFamily, !snapshot.members.isEmpty {
                    Section("Effectué par") {
                        Picker("Membre", selection: $performer) {
                            Text("Non précisé").tag(UUID?.none)
                            ForEach(snapshot.activeMembers) { member in
                                Text(member.name).tag(UUID?.some(member.id))
                            }
                        }
                    }
                }
                Section("Note") {
                    TextField("Facultatif", text: $note, axis: .vertical).lineLimit(2...5)
                }
                if let last = store.snapshot?.logs(forItem: item.id).first,
                   ConflictResolverHint.isRecent(last.recordedAt) {
                    Section {
                        Label("Déjà enregistré \(Formatters.pastText(last.cleanedAt).lowercased()) à \(Formatters.time(last.cleanedAt)).", systemImage: "info.circle")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(item.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler", systemImage: "xmark", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer", systemImage: "checkmark") {
                        CleanAction.perform(item: item, store: store, router: router, at: date, by: performer, note: note)
                        dismiss()
                    }
                }
            }
            .onAppear { performer = store.snapshot?.deviceMemberID }
        }
        .presentationDetents([.medium, .large])
    }
}

enum ConflictResolverHint {
    /// Un nettoyage saisi il y a moins de 10 minutes mérite d'être signalé.
    static func isRecent(_ date: Date) -> Bool { Date().timeIntervalSince(date) < 600 }
}

/// Report à une date choisie.
struct CustomSnoozeSheet: View {
    @Environment(HomeStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var item: HomeSnapshot.ItemInfo
    @State private var date = Date().addingTimeInterval(86_400)

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Nouveau rappel", selection: $date, in: Date()..., displayedComponents: [.date, .hourAndMinute])
                        .datePickerStyle(.graphical)
                } footer: {
                    Text("Le report décale seulement le rappel. La date du dernier nettoyage et la fréquence ne changent pas.")
                }
            }
            .navigationTitle("Reporter")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler", systemImage: "xmark", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Reporter", systemImage: "checkmark") {
                        store.snooze(item.id, option: .custom(date))
                        dismiss()
                    }
                }
            }
        }
        .presentationDetents([.large])
    }
}

/// Bandeau flottant « Annuler » après un nettoyage (couche fonctionnelle : verre).
struct UndoToast: View {
    @Environment(HomeStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let candidate = router.undoCandidate {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityHidden(true)
                Text(candidate.message).font(.subheadline.weight(.medium)).lineLimit(2)
                Spacer(minLength: 4)
                Button("Annuler") {
                    store.deleteLog(candidate.logID)
                    withAnimation(reduceMotion ? nil : .smooth) { router.undoCandidate = nil }
                }
                .font(.subheadline.weight(.semibold))
                .buttonStyle(.plain)
                .foregroundStyle(.tint)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .glassEffect(.regular, in: .capsule)
            .padding(.horizontal, 16)
            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            .task(id: candidate.id) {
                try? await Task.sleep(for: .seconds(6))
                guard router.undoCandidate?.id == candidate.id else { return }
                withAnimation(reduceMotion ? nil : .smooth) { router.undoCandidate = nil }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAction(named: "Annuler") { store.deleteLog(candidate.logID); router.undoCandidate = nil }
        }
    }
}
