import HomeFlowCore
import SwiftUI

/// Fiche d'un élément : état, fréquence, dates, responsable, historique, actions.
struct ItemDetailView: View {
    @Environment(HomeStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.dismiss) private var dismiss
    var itemID: UUID

    @State private var showEditor = false
    @State private var showCleanDetails = false
    @State private var showCustomSnooze = false
    @State private var editingLog: CleaningLogRecord?
    @State private var confirmDelete = false
    @State private var showNextPicker = false

    var body: some View {
        if let snapshot = store.snapshot, let item = snapshot.items[itemID] {
            content(snapshot, item)
        } else {
            ContentUnavailableView("Élément supprimé", systemImage: "trash")
        }
    }

    private func content(_ snapshot: HomeSnapshot, _ item: HomeSnapshot.ItemInfo) -> some View {
        let schedule = item.evaluation.schedule
        let logs = snapshot.logs(forItem: itemID)
        return List {
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 14) {
                        Image(systemName: item.symbol)
                            .font(.title2.weight(.medium))
                            .foregroundStyle(item.roomColor.color)
                            .frame(width: 52, height: 52)
                            .background(item.roomColor.color.opacity(0.14), in: .rect(cornerRadius: 14))
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.name).font(.title2.weight(.bold)).fontDesign(.rounded)
                            Label(item.roomName, systemImage: item.roomSymbol).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    StatusBadge(status: item.status)
                        .font(.subheadline.weight(.semibold))
                }
                .padding(.vertical, 6)
            }

            Section("Calendrier") {
                LabeledContent("Fréquence", value: item.definition.frequency.label)
                LabeledContent("Dernier nettoyage") {
                    Text(schedule.lastCleanedAt.map { "\(Formatters.pastText($0)) · \($0.formatted(date: .abbreviated, time: .omitted))" } ?? "Jamais")
                }
                LabeledContent("Prochain nettoyage") {
                    Text(schedule.dueDate.map { "\(Formatters.dueText($0)) · \(Formatters.dayAndTime($0))" } ?? "Sans échéance")
                        .foregroundStyle(item.status == .overdue ? .red : .primary)
                }
                if let snooze = schedule.activeSnooze {
                    LabeledContent("Reporté au") { Text(Formatters.dayAndTime(snooze)).foregroundStyle(.indigo) }
                    Button("Annuler le report", systemImage: "arrow.uturn.backward") { store.clearSnooze(itemID) }
                }
                LabeledContent("Rappel", value: item.definition.notificationsEnabled && item.roomNotificationsEnabled
                               ? "à \(Formatters.reminder(item.definition.reminderTime))" : "Désactivé")
            }

            if snapshot.isFamily {
                responsibilitySection(snapshot, item)
            }

            if !item.notes.isEmpty || item.estimatedMinutes != nil || item.definition.priority != .normal {
                Section("Détails") {
                    if item.definition.priority != .normal { LabeledContent("Priorité", value: item.definition.priority.label) }
                    if let minutes = item.estimatedMinutes { LabeledContent("Durée estimée", value: "\(minutes) min") }
                    if !item.notes.isEmpty { Text(item.notes) }
                }
            }

            Section {
                if logs.isEmpty {
                    Text("Aucun nettoyage enregistré pour l'instant.").foregroundStyle(.secondary)
                }
                ForEach(logs.prefix(50)) { log in
                    Button { editingLog = log } label: {
                        LogRow(log: log, snapshot: snapshot, showItem: false)
                    }
                    .buttonStyle(.plain)
                    .swipeActions {
                        Button("Supprimer", systemImage: "trash", role: .destructive) { store.deleteLog(log.id) }
                    }
                }
            } header: {
                HStack {
                    Text("Historique")
                    Spacer()
                    Text("\(logs.count) nettoyage\(logs.count > 1 ? "s" : "")")
                }
            } footer: {
                let late = logs.filter { store.engine.wasLate(cleanedAt: $0.cleanedAt, dueAt: $0.dueAt) }.count
                if late > 0 { Text("\(late) nettoyage\(late > 1 ? "s" : "") après l'échéance.") }
            }

            Section {
                Button(item.definition.isActive ? "Désactiver l'élément" : "Réactiver l'élément", systemImage: item.definition.isActive ? "pause.circle" : "play.circle") {
                    store.setItemActive(itemID, !item.definition.isActive)
                }
                Button("Supprimer l'élément", systemImage: "trash", role: .destructive) { confirmDelete = true }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(item.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Modifier", systemImage: "pencil") { showEditor = true }
            }
        }
        .safeAreaBar(edge: .bottom) {
            if item.definition.isActive {
                actionBar(item)
            }
        }
        .sheet(isPresented: $showEditor) { ItemEditorView(mode: .edit(itemID)) }
        .sheet(isPresented: $showCleanDetails) { CleanDetailsSheet(item: item) }
        .sheet(isPresented: $showCustomSnooze) { CustomSnoozeSheet(item: item) }
        .sheet(item: $editingLog) { LogEditorSheet(log: $0) }
        .confirmationDialog("Supprimer « \(item.name) » ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer", role: .destructive) {
                store.deleteItem(itemID)
                dismiss()
            }
        } message: {
            Text("L'historique de ses nettoyages est conservé.")
        }
    }

    @ViewBuilder private func responsibilitySection(_ snapshot: HomeSnapshot, _ item: HomeSnapshot.ItemInfo) -> some View {
        Section("Responsable") {
            LabeledContent("Attribution", value: item.definition.assignmentMode.label)
            switch item.evaluation.responsibility {
            case .member(let id):
                if let member = snapshot.member(id) {
                    HStack(spacing: 10) {
                        MemberAvatar(member: member, size: 30)
                        Text(item.definition.assignmentMode == .rotation
                             ? "C'est au tour de \(member.name) de nettoyer « \(item.name) »."
                             : "\(member.name) s'en occupe.")
                    }
                }
            case .everyone:
                Text("Tâche commune : n'importe qui peut la faire.").foregroundStyle(.secondary)
            case .unassigned:
                Label("Personne n'est disponible pour cette tâche. Modifiez l'attribution.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
            }
            if item.definition.assignmentMode == .rotation {
                let order = FamilyRotationEngine.normalizedOrder(item.definition.rotationOrder, knownMembers: snapshot.members.map(\.id), appendMissing: false)
                Text(order.compactMap { snapshot.member($0)?.name }.joined(separator: " → "))
                    .font(.footnote).foregroundStyle(.secondary)
                Menu("Désigner le prochain responsable") {
                    ForEach(snapshot.activeMembers) { member in
                        Button(member.name) { store.setNextResponsible(itemID, member: member.id) }
                    }
                    if item.definition.manualNextMember != nil {
                        Divider()
                        Button("Reprendre l'ordre normal") { store.setNextResponsible(itemID, member: nil) }
                    }
                }
            }
        }
    }

    /// Barre d'actions flottante : couche fonctionnelle, en verre.
    private func actionBar(_ item: HomeSnapshot.ItemInfo) -> some View {
        GlassEffectContainer(spacing: 12) {
            HStack(spacing: 12) {
                Menu {
                    ForEach(SnoozeOption.quickOptions, id: \.self) { option in
                        Button(option.label, systemImage: option.systemImage) { store.snooze(itemID, option: option) }
                    }
                    Button("Choisir une date…", systemImage: "calendar.badge.clock") { showCustomSnooze = true }
                } label: {
                    Label("Reporter", systemImage: "clock.arrow.circlepath")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glass)
                .controlSize(.large)

                Button {
                    CleanAction.perform(item: item, store: store, router: router)
                } label: {
                    Label("Nettoyé", systemImage: "checkmark")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .tint(.green)
                .controlSize(.large)
                .contextMenu {
                    Button("Nettoyé… (date, note)", systemImage: "square.and.pencil") { showCleanDetails = true }
                }
            }
        }
        .padding(.horizontal, Metrics.gutter)
        .padding(.bottom, 8)
    }
}

/// Ligne d'historique.
struct LogRow: View {
    var log: CleaningLogRecord
    var snapshot: HomeSnapshot
    var showItem = true

    var body: some View {
        HStack(spacing: 12) {
            if let member = snapshot.member(log.performedBy) {
                MemberAvatar(member: member, size: 30)
            } else {
                Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(.green).frame(width: 30)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(showItem ? log.taskName : Formatters.dayAndTime(log.cleanedAt))
                    .font(.body.weight(.medium))
                HStack(spacing: 4) {
                    if showItem {
                        Text(log.roomName)
                        Text("·")
                        Text(Formatters.time(log.cleanedAt))
                    }
                    if snapshot.isFamily {
                        if showItem { Text("·") }
                        Text(snapshot.member(log.performedBy)?.name ?? (log.performedBy == nil ? "Non précisé" : "Ancien membre"))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if !log.note.isEmpty {
                    Text(log.note).font(.caption).foregroundStyle(.secondary).italic()
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Correction d'une entrée d'historique.
struct LogEditorSheet: View {
    @Environment(HomeStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var log: CleaningLogRecord

    @State private var date = Date()
    @State private var note = ""
    @State private var performer: UUID?
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Élément", value: log.taskName)
                    LabeledContent("Pièce", value: log.roomName)
                }
                Section("Correction") {
                    DatePicker("Date réelle", selection: $date, in: ...Date(), displayedComponents: [.date, .hourAndMinute])
                    if let snapshot = store.snapshot, snapshot.isFamily {
                        Picker("Effectué par", selection: $performer) {
                            Text("Non précisé").tag(UUID?.none)
                            ForEach(snapshot.members) { Text($0.name).tag(UUID?.some($0.id)) }
                        }
                    }
                    TextField("Note", text: $note, axis: .vertical).lineLimit(1...4)
                }
                Section {
                    Button("Supprimer ce nettoyage", systemImage: "trash", role: .destructive) { confirmDelete = true }
                } footer: {
                    Text("La prochaine échéance et la rotation seront recalculées.")
                }
            }
            .navigationTitle("Nettoyage")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler", systemImage: "xmark", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer", systemImage: "checkmark") {
                        store.updateLog(log.id, cleanedAt: date, note: note, performedBy: performer)
                        dismiss()
                    }
                }
            }
            .confirmationDialog("Supprimer ce nettoyage ?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) {
                    store.deleteLog(log.id)
                    dismiss()
                }
            }
            .onAppear {
                date = log.cleanedAt
                note = log.note
                performer = log.performedBy
            }
        }
        .presentationDetents([.medium, .large])
    }
}
