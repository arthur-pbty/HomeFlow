import HomeFlowCore
import SwiftUI

/// Création ou modification d'un élément.
struct ItemEditorView: View {
    enum Mode {
        case create(ItemDraft)
        case edit(UUID)
    }

    @Environment(HomeStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var mode: Mode

    @State private var draft = ItemDraft(roomID: UUID())
    @State private var loaded = false
    @State private var customFrequency = false
    @State private var answerKind = 1
    @State private var answerDate = Date()
    @State private var hasEstimate = false

    private var isCreating: Bool {
        if case .create = mode { return true }
        return false
    }

    var body: some View {
        NavigationStack {
            Form {
                identitySection
                if isCreating, let room = store.snapshot?.room(draft.roomID) {
                    suggestionsSection(room)
                }
                frequencySection
                if isCreating { lastCleanedSection }
                remindersSection
                if store.snapshot?.isFamily == true { AssignmentEditor(draft: $draft) }
                detailsSection
            }
            .navigationTitle(isCreating ? (draft.kind == .task ? "Nouvelle tâche" : "Nouvel élément") : "Modifier")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler", systemImage: "xmark", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isCreating ? "Ajouter" : "Enregistrer", systemImage: "checkmark") { save() }
                        .disabled(!draft.isValid)
                }
            }
            .onAppear(perform: load)
        }
    }

    // MARK: - Sections

    private var identitySection: some View {
        Section {
            TextField(draft.kind == .task ? "Ex. : Nettoyer le sol" : "Ex. : Douche", text: $draft.name)
                .font(.headline)
            Picker("Type", selection: $draft.kind) {
                ForEach(ItemKind.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            if let rooms = store.snapshot?.rooms, !rooms.isEmpty {
                Picker("Pièce", selection: $draft.roomID) {
                    ForEach(rooms) { room in
                        Label(room.name, systemImage: room.symbol).tag(room.id)
                    }
                }
            }
            DisclosureGroup {
                SymbolPicker(selection: $draft.symbol, symbols: RoomTemplateLibrary.itemSymbols, tint: store.snapshot?.room(draft.roomID)?.color.color ?? .accentColor)
            } label: {
                HStack {
                    Text("Icône")
                    Spacer()
                    Image(systemName: draft.symbol).foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder private func suggestionsSection(_ room: HomeSnapshot.RoomInfo) -> some View {
        let template = room.templateID.flatMap(RoomTemplateLibrary.template(id:)) ?? RoomTemplateLibrary.all.first { $0.name == room.name }
        let suggestions = (template?.suggestions ?? RoomTemplateLibrary.genericSuggestions).filter { $0.kind == draft.kind }
        if draft.name.isEmpty, !suggestions.isEmpty {
            Section("Suggestions") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions) { suggestion in
                            Button {
                                draft.name = suggestion.name
                                draft.symbol = suggestion.systemImage
                                draft.frequency = suggestion.frequency
                                draft.estimatedMinutes = suggestion.estimatedMinutes
                                hasEstimate = suggestion.estimatedMinutes != nil
                                customFrequency = !suggestion.frequency.isPreset
                            } label: {
                                Label(suggestion.name, systemImage: suggestion.systemImage)
                                    .font(.subheadline)
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }
        }
    }

    private var frequencySection: some View {
        Section {
            Picker("Fréquence", selection: Binding(
                get: { customFrequency ? nil : draft.frequency },
                set: { value in
                    if let value {
                        customFrequency = false
                        draft.frequency = value
                    } else {
                        customFrequency = true
                    }
                }
            )) {
                ForEach(Frequency.presets, id: \.self) { Text($0.label).tag(Optional($0)) }
                Text("Personnalisée…").tag(Frequency?.none)
            }
            if customFrequency {
                Stepper(value: Binding(get: { draft.frequency.value }, set: { draft.frequency = Frequency(value: $0, unit: draft.frequency.unit) }), in: 1...Frequency.maximumValue) {
                    Text("Tous les \(draft.frequency.value) \(draft.frequency.unit.label(for: draft.frequency.value))")
                }
                Picker("Unité", selection: Binding(get: { draft.frequency.unit }, set: { draft.frequency = Frequency(value: draft.frequency.value, unit: $0) })) {
                    Text("Jours").tag(FrequencyUnit.day)
                    Text("Semaines").tag(FrequencyUnit.week)
                    Text("Mois").tag(FrequencyUnit.month)
                }
                .pickerStyle(.segmented)
            }
        } header: {
            Text("Fréquence")
        } footer: {
            Text("La prochaine échéance est toujours calculée à partir de la date réelle du dernier nettoyage.")
        }
    }

    private var lastCleanedSection: some View {
        Section {
            Picker("Réponse", selection: $answerKind) {
                Text("Aujourd'hui").tag(1)
                Text("Hier").tag(2)
                Text("Choisir une date").tag(3)
                Text("Définir la première échéance").tag(4)
            }
            .pickerStyle(.inline)
            .labelsHidden()
            if answerKind == 3 {
                DatePicker("Nettoyé le", selection: $answerDate, in: ...Date(), displayedComponents: .date)
            } else if answerKind == 4 {
                DatePicker("Première échéance", selection: $answerDate, in: Date()..., displayedComponents: .date)
            }
        } header: {
            Text("Quand cet élément a-t-il été nettoyé pour la dernière fois ?").textCase(nil)
        } footer: {
            if let preview = previewDue {
                Text("Prochaine échéance : \(preview.formatted(date: .complete, time: .shortened)).")
            }
        }
    }

    private var remindersSection: some View {
        Section("Rappel") {
            Toggle("Notifications", isOn: $draft.notificationsEnabled)
            DatePicker("Heure du rappel", selection: Binding(get: { draft.reminderTime.asDate }, set: { draft.reminderTime = ReminderTime(date: $0) }), displayedComponents: .hourAndMinute)
            if !isCreating {
                Toggle("Élément actif", isOn: $draft.isActive)
            }
        }
    }

    private var detailsSection: some View {
        Section("Détails (facultatif)") {
            Picker("Priorité", selection: $draft.priority) {
                ForEach(TaskPriority.allCases) { Text($0.label).tag($0) }
            }
            Toggle("Durée estimée", isOn: $hasEstimate)
            if hasEstimate {
                Stepper(value: Binding(get: { draft.estimatedMinutes ?? 10 }, set: { draft.estimatedMinutes = $0 }), in: 1...480, step: 5) {
                    Text("\(draft.estimatedMinutes ?? 10) min")
                }
            }
            TextField("Description, produit à utiliser…", text: $draft.notes, axis: .vertical)
                .lineLimit(2...6)
        }
    }

    // MARK: - Logique

    private var answer: LastCleanedAnswer {
        switch answerKind {
        case 2: .yesterday
        case 3: .date(answerDate)
        case 4: .firstDue(answerDate)
        default: .today
        }
    }

    private var previewDue: Date? {
        let engine = store.engine
        switch answer {
        case .today: return engine.nextDueDate(after: Date(), frequency: draft.frequency, reminderTime: draft.reminderTime)
        case .yesterday: return engine.nextDueDate(after: Date().addingTimeInterval(-86_400), frequency: draft.frequency, reminderTime: draft.reminderTime)
        case .date(let date): return engine.nextDueDate(after: date, frequency: draft.frequency, reminderTime: draft.reminderTime)
        case .firstDue(let date): return draft.reminderTime.applied(to: date, calendar: engine.calendar)
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        switch mode {
        case .create(let initial):
            draft = initial
        case .edit(let id):
            if let existing = store.draft(for: id) { draft = existing }
        }
        customFrequency = !draft.frequency.isPreset
        hasEstimate = draft.estimatedMinutes != nil
    }

    private func save() {
        if !hasEstimate { draft.estimatedMinutes = nil }
        switch mode {
        case .create:
            draft.lastCleaned = answer
            store.addItem(draft)
        case .edit(let id):
            store.updateItem(id, with: draft)
        }
        dismiss()
    }
}

/// Attribution en mode famille : tout le monde, personne désignée, rotation.
struct AssignmentEditor: View {
    @Environment(HomeStore.self) private var store
    @Binding var draft: ItemDraft

    var body: some View {
        let members = store.snapshot?.members ?? []
        Section {
            Picker("Attribution", selection: $draft.assignmentMode) {
                ForEach(AssignmentMode.allCases) { Label($0.label, systemImage: $0.systemImage).tag($0) }
            }
            switch draft.assignmentMode {
            case .everyone:
                EmptyView()
            case .designated:
                Picker("Responsable", selection: $draft.designatedMemberID) {
                    Text("Choisir…").tag(UUID?.none)
                    ForEach(members.filter(\.isActive)) { Text($0.name).tag(UUID?.some($0.id)) }
                }
            case .rotation:
                RotationOrderEditor(order: $draft.rotationOrder, excluded: $draft.rotationExcluded, members: members)
            }
        } header: {
            Text("Qui s'en occupe ?")
        } footer: {
            switch draft.assignmentMode {
            case .everyone: Text("Tâche commune : n'importe quel membre peut la faire.")
            case .designated: Text("Un seul membre est responsable de cet élément.")
            case .rotation: Text("Après chaque nettoyage validé, la responsabilité passe au membre suivant. Un report ne fait pas tourner la rotation.")
            }
        }
        .onChange(of: draft.assignmentMode) { _, mode in
            if mode == .rotation, draft.rotationOrder.isEmpty {
                draft.rotationOrder = members.filter(\.isActive).map(\.id)
            }
        }
    }
}

/// Ordre de rotation : réordonner, exclure temporairement.
struct RotationOrderEditor: View {
    @Binding var order: [UUID]
    @Binding var excluded: Set<UUID>
    var members: [HomeSnapshot.MemberInfo]

    var body: some View {
        let ordered = FamilyRotationEngine.normalizedOrder(order, knownMembers: members.map(\.id), appendMissing: false)
        ForEach(Array(ordered.enumerated()), id: \.element) { index, id in
            if let member = members.first(where: { $0.id == id }) {
                HStack {
                    Text("\(index + 1).").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary).frame(width: 22)
                    MemberAvatar(member: member, size: 26)
                    Text(member.name).foregroundStyle(excluded.contains(id) || !member.isActive ? .secondary : .primary)
                    if !member.isActive { Text("inactif").font(.caption).foregroundStyle(.secondary) }
                    Spacer()
                    Button {
                        if excluded.contains(id) { excluded.remove(id) } else { excluded.insert(id) }
                    } label: {
                        Image(systemName: excluded.contains(id) ? "pause.circle.fill" : "checkmark.circle.fill")
                            .foregroundStyle(excluded.contains(id) ? Color.orange : Color.green)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(excluded.contains(id) ? "Réintégrer \(member.name)" : "Exclure temporairement \(member.name)")
                    VStack(spacing: 2) {
                        Button { move(id, by: -1, in: ordered) } label: { Image(systemName: "chevron.up") }
                            .disabled(index == 0).accessibilityLabel("Monter \(member.name)")
                        Button { move(id, by: 1, in: ordered) } label: { Image(systemName: "chevron.down") }
                            .disabled(index == ordered.count - 1).accessibilityLabel("Descendre \(member.name)")
                    }
                    .buttonStyle(.borderless)
                    .font(.caption)
                }
            }
        }
        let missing = members.filter { !ordered.contains($0.id) }
        if !missing.isEmpty {
            Menu("Ajouter à la rotation") {
                ForEach(missing) { member in
                    Button(member.name) { order = ordered + [member.id] }
                }
            }
        }
    }

    private func move(_ id: UUID, by offset: Int, in current: [UUID]) {
        var list = current
        guard let index = list.firstIndex(of: id) else { return }
        let target = index + offset
        guard list.indices.contains(target) else { return }
        list.swapAt(index, target)
        order = list
    }
}

/// Ajout rapide depuis l'accueil : choix de la pièce puis formulaire.
struct QuickAddItemSheet: View {
    @Environment(HomeStore.self) private var store
    var kind: ItemKind

    var body: some View {
        if let room = store.snapshot?.rooms.first {
            ItemEditorView(mode: .create(store.newDraft(roomID: room.id, kind: kind)))
        } else {
            NewRoomFlow()
        }
    }
}
