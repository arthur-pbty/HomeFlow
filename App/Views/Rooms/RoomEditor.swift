import HomeFlowCore
import SwiftUI

/// Modification d'une pièce existante.
struct RoomEditorSheet: View {
    @Environment(HomeStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var roomID: UUID

    @State private var name = ""
    @State private var symbol = "house"
    @State private var color: PaletteColor = .sage
    @State private var notifications = true
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        Spacer()
                        RoomIcon(symbol: symbol, color: color, size: 72)
                        Spacer()
                    }
                    .listRowBackground(Color.clear)
                }
                Section("Nom") {
                    TextField("Nom de la pièce", text: $name)
                }
                Section("Couleur") { ColorPalettePicker(selection: $color) }
                Section("Icône") { SymbolPicker(selection: $symbol, symbols: RoomTemplateLibrary.roomSymbols, tint: color.color) }
                Section {
                    Toggle("Rappels pour cette pièce", isOn: $notifications)
                } footer: {
                    Text("Désactivé, aucun élément de la pièce n'envoie de notification.")
                }
            }
            .navigationTitle("Modifier la pièce")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler", systemImage: "xmark", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer", systemImage: "checkmark") {
                        store.updateRoom(roomID, name: name, symbol: symbol, color: color, notificationsEnabled: notifications)
                        dismiss()
                    }
                    .disabled(name.trimmed.isEmpty)
                }
            }
            .onAppear {
                guard !loaded, let room = store.snapshot?.room(roomID) else { return }
                loaded = true
                name = room.name
                symbol = room.symbol
                color = room.color
                notifications = room.notificationsEnabled
            }
        }
    }
}

/// Création d'une pièce : modèle prédéfini ou pièce personnalisée,
/// puis sélection des éléments suggérés.
struct NewRoomFlow: View {
    @Environment(\.dismiss) private var dismiss
    @State private var path: [Step] = []

    enum Step: Hashable {
        case template(String)
        case custom
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    Button { path.append(.custom) } label: {
                        Label { Text("Pièce personnalisée").foregroundStyle(.primary) } icon: { RoomIcon(symbol: "plus", color: .slate, size: 32) }
                    }
                }
                Section("Modèles") {
                    ForEach(RoomTemplateLibrary.all) { template in
                        Button { path.append(.template(template.id)) } label: {
                            HStack {
                                Label { Text(template.name).foregroundStyle(.primary) } icon: { RoomIcon(symbol: template.systemImage, color: template.color, size: 32) }
                                Spacer()
                                Text("\(template.suggestions.count) suggestions").font(.caption).foregroundStyle(.secondary)
                                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Nouvelle pièce")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler", systemImage: "xmark", role: .cancel) { dismiss() } }
            }
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .template(let id):
                    NewRoomDetailsView(template: RoomTemplateLibrary.template(id: id), onDone: { dismiss() })
                case .custom:
                    NewRoomDetailsView(template: nil, onDone: { dismiss() })
                }
            }
        }
    }
}

/// Élément suggéré modifiable avant ajout.
struct SuggestionChoice: Identifiable, Hashable {
    var suggestion: ItemSuggestion
    var isSelected = true
    var frequency: Frequency
    var id: String { suggestion.id }
}

/// Nom, icône, couleur et éléments de la nouvelle pièce.
struct NewRoomDetailsView: View {
    @Environment(HomeStore.self) private var store
    var template: RoomTemplate?
    var onDone: () -> Void

    @State private var name = ""
    @State private var symbol = "house"
    @State private var color: PaletteColor = .sage
    @State private var choices: [SuggestionChoice] = []
    @State private var lastCleaned: LastCleanedAnswer?
    @State private var loaded = false

    var body: some View {
        Form {
            Section("Nom") {
                TextField("Nom de la pièce", text: $name)
            }
            Section("Apparence") {
                ColorPalettePicker(selection: $color)
                DisclosureGroup("Icône") {
                    SymbolPicker(selection: $symbol, symbols: RoomTemplateLibrary.roomSymbols, tint: color.color)
                }
            }
            SuggestionChoicesSection(choices: $choices, lastCleaned: $lastCleaned)
        }
        .navigationTitle(template?.name ?? "Pièce personnalisée")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Ajouter", systemImage: "checkmark") { save() }
                    .disabled(name.trimmed.isEmpty || (selectedCount > 0 && lastCleaned == nil))
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            name = template?.name ?? ""
            symbol = template?.systemImage ?? "house"
            color = template?.color ?? .sage
            let suggestions = template?.suggestions ?? RoomTemplateLibrary.genericSuggestions
            choices = suggestions.map { SuggestionChoice(suggestion: $0, isSelected: template != nil, frequency: $0.frequency) }
        }
    }

    private var selectedCount: Int { choices.filter(\.isSelected).count }

    private func save() {
        let drafts = SuggestionChoicesSection.drafts(from: choices, lastCleaned: lastCleaned, store: store)
        store.addRoom(from: template, name: name, symbol: symbol, color: color, items: drafts)
        onDone()
    }
}

/// Liste cochable de suggestions + question « dernier nettoyage ».
struct SuggestionChoicesSection: View {
    @Binding var choices: [SuggestionChoice]
    @Binding var lastCleaned: LastCleanedAnswer?

    @State private var answerKind = 0
    @State private var pickedDate = Date()

    var body: some View {
        Section {
            ForEach($choices) { $choice in
                HStack(spacing: 12) {
                    Button {
                        choice.isSelected.toggle()
                    } label: {
                        Image(systemName: choice.isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(choice.isSelected ? Color.accentColor : .secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(choice.suggestion.name)
                    .accessibilityValue(choice.isSelected ? "Sélectionné" : "Non sélectionné")
                    Image(systemName: choice.suggestion.systemImage).foregroundStyle(.secondary).frame(width: 24)
                        .accessibilityHidden(true)
                    Text(choice.suggestion.name)
                    Spacer()
                    Menu {
                        ForEach(Frequency.presets, id: \.self) { frequency in
                            Button(frequency.label) { choice.frequency = frequency }
                        }
                    } label: {
                        Text(choice.frequency.shortLabel).font(.subheadline).foregroundStyle(.tint)
                    }
                    .accessibilityLabel("Fréquence : \(choice.frequency.label)")
                }
            }
        } header: {
            HStack {
                Text("Éléments à entretenir")
                Spacer()
                Button(choices.allSatisfy(\.isSelected) ? "Tout décocher" : "Tout cocher") {
                    let all = !choices.allSatisfy(\.isSelected)
                    for index in choices.indices { choices[index].isSelected = all }
                }
                .font(.caption)
                .textCase(nil)
            }
        } footer: {
            Text("Fréquences indicatives, modifiables à tout moment.")
        }

        if choices.contains(where: \.isSelected) {
            Section {
                Picker("Dernier nettoyage", selection: $answerKind) {
                    Text("À préciser").tag(0)
                    Text("Aujourd'hui").tag(1)
                    Text("Hier").tag(2)
                    Text("Choisir une date").tag(3)
                    Text("Première échéance").tag(4)
                }
                .pickerStyle(.menu)
                if answerKind == 3 {
                    DatePicker("Nettoyé le", selection: $pickedDate, in: ...Date(), displayedComponents: .date)
                } else if answerKind == 4 {
                    DatePicker("À faire le", selection: $pickedDate, in: Date()..., displayedComponents: .date)
                }
            } header: {
                Text("Quand ces éléments ont-ils été nettoyés pour la dernière fois ?")
                    .textCase(nil)
            } footer: {
                Text("Vous pourrez corriger chaque élément ensuite.")
            }
            .onChange(of: answerKind) { updateAnswer() }
            .onChange(of: pickedDate) { updateAnswer() }
        }
    }

    private func updateAnswer() {
        switch answerKind {
        case 1: lastCleaned = .today
        case 2: lastCleaned = .yesterday
        case 3: lastCleaned = .date(pickedDate)
        case 4: lastCleaned = .firstDue(pickedDate)
        default: lastCleaned = nil
        }
    }

    @MainActor
    static func drafts(from choices: [SuggestionChoice], lastCleaned: LastCleanedAnswer?, store: HomeStore) -> [ItemDraft] {
        choices.filter(\.isSelected).map { choice in
            var draft = store.newDraft(roomID: UUID(), kind: choice.suggestion.kind)
            draft.name = choice.suggestion.name
            draft.symbol = choice.suggestion.systemImage
            draft.frequency = choice.frequency
            draft.estimatedMinutes = choice.suggestion.estimatedMinutes
            draft.lastCleaned = lastCleaned
            return draft
        }
    }
}

/// Ajout de suggestions à une pièce existante (éléments absents seulement).
struct SuggestionsSheet: View {
    @Environment(HomeStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var roomID: UUID

    @State private var choices: [SuggestionChoice] = []
    @State private var lastCleaned: LastCleanedAnswer?
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            Form {
                if choices.isEmpty {
                    ContentUnavailableView("Toutes les suggestions sont déjà présentes", systemImage: "checkmark.seal")
                } else {
                    SuggestionChoicesSection(choices: $choices, lastCleaned: $lastCleaned)
                }
            }
            .navigationTitle("Suggestions")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler", systemImage: "xmark", role: .cancel) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ajouter", systemImage: "checkmark") {
                        let drafts = SuggestionChoicesSection.drafts(from: choices, lastCleaned: lastCleaned, store: store)
                            .map { var d = $0; d.roomID = roomID; return d }
                        store.addItems(drafts)
                        dismiss()
                    }
                    .disabled(!choices.contains(where: \.isSelected) || lastCleaned == nil)
                }
            }
            .onAppear {
                guard !loaded, let snapshot = store.snapshot, let room = snapshot.room(roomID) else { return }
                loaded = true
                let existing = Set(snapshot.items(in: roomID).map { $0.name.lowercased() })
                let source = room.templateID.flatMap(RoomTemplateLibrary.template(id:))?.suggestions
                    ?? RoomTemplateLibrary.all.first { $0.name == room.name }?.suggestions
                    ?? RoomTemplateLibrary.genericSuggestions
                choices = source.filter { !existing.contains($0.name.lowercased()) }
                    .map { SuggestionChoice(suggestion: $0, isSelected: true, frequency: $0.frequency) }
            }
        }
    }
}
