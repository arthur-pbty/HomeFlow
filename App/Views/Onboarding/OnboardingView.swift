import HomeFlowCore
import SwiftUI

/// Premier lancement (ou nouveau foyer) : mode, nom, membres, rappels, pièces.
struct OnboardingView: View {
    var isAdditionalHousehold = false

    @Environment(HomeStore.self) private var store
    @Environment(NotificationManager.self) private var notifications
    @Environment(DevicePreferences.self) private var preferences
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    enum Step: Int, CaseIterable {
        case welcome, mode, household, members, notifications, rooms
    }

    @State private var step: Step = .welcome
    @State private var mode: HouseholdMode = .solo
    @State private var householdName = ""
    @State private var firstName = ""
    @State private var otherMembers: [String] = []
    @State private var newMember = ""
    @State private var selectedRooms: Set<String> = ["kitchen", "living", "bathroom", "bedroom", "toilet"]

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    Group {
                        switch step {
                        case .welcome: welcome
                        case .mode: modeStep
                        case .household: householdStep
                        case .members: membersStep
                        case .notifications: notificationStep
                        case .rooms: roomsStep
                        }
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
                    .id(step)
                }
            }
            .safeAreaBar(edge: .bottom) { footer }
            .toolbar {
                if step != .welcome {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Retour", systemImage: "chevron.left") { go(back: true) }
                    }
                }
                if isAdditionalHousehold {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Fermer", systemImage: "xmark") { dismiss() }
                    }
                }
            }
        }
        .interactiveDismissDisabled(!isAdditionalHousehold)
    }

    // MARK: - Étapes

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 28) {
            Image(systemName: "house.and.flag.fill")
                .font(.system(size: 56, weight: .semibold))
                .foregroundStyle(.tint)
                .padding(.top, 40)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 10) {
                Text("HomeFlow").font(.largeTitle.weight(.bold)).fontDesign(.rounded)
                Text("L'entretien de la maison, au bon rythme.").font(.title3).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 20) {
                feature("calendar.badge.clock", "Des échéances justes", "Chaque élément a sa fréquence. Nettoyé plus tôt ou plus tard ? Le prochain rappel repart de la date réelle.")
                feature("bell.badge", "Des rappels utiles", "Une notification quand c'est le moment, un résumé du jour. Sans serveur.")
                feature("person.3", "À plusieurs, sans disputes", "Attribuez les tâches ou faites-les tourner automatiquement entre les membres.")
            }
            Text("Gratuit, sans publicité ni compte à créer.").font(.footnote).foregroundStyle(.secondary)
            Label("Invité dans un foyer ? Ouvrez simplement le lien d'invitation reçu par Messages ou Mail.", systemImage: "link")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private func feature(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.title2).foregroundStyle(.tint).frame(width: 34).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(text).font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private var modeStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            title("Comment allez-vous utiliser HomeFlow ?", "Vous pourrez changer à tout moment.")
            choice(.solo, "person", "Seul", "Je gère l'entretien de mon logement.")
            choice(.family, "person.3", "En famille", "Nous partageons les tâches entre plusieurs personnes.")
        }
    }

    private func choice(_ value: HouseholdMode, _ symbol: String, _ title: String, _ text: String) -> some View {
        Button { mode = value } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.title2).frame(width: 40).foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline).foregroundStyle(.primary)
                    Text(text).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: mode == value ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(mode == value ? Color.accentColor : .secondary)
            }
            .padding(18)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: Metrics.cardRadius))
            .overlay {
                if mode == value {
                    RoundedRectangle(cornerRadius: Metrics.cardRadius).stroke(Color.accentColor, lineWidth: 2)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(mode == value ? .isSelected : [])
    }

    private var householdStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            title(mode == .family ? "Votre foyer" : "Votre logement", "Ces informations restent sur votre iPhone.")
            field("Nom du foyer", text: $householdName, prompt: mode == .family ? "Ex. : Maison Martin" : "Ex. : Mon appartement")
            field("Votre prénom", text: $firstName, prompt: "Ex. : Arthur")
                .textContentType(.givenName)
        }
    }

    private var membersStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            title("Qui vit avec vous ?", "Ajoutez les membres qui participeront. Vous pourrez les inviter sur leur iPhone plus tard.")
            VStack(spacing: 10) {
                memberLine(firstName.isEmpty ? "Moi" : firstName, isOwner: true)
                ForEach(otherMembers.indices, id: \.self) { index in
                    memberLine(otherMembers[index], isOwner: false) { otherMembers.remove(at: index) }
                }
            }
            HStack {
                TextField("Prénom", text: $newMember)
                    .textContentType(.givenName)
                    .submitLabel(.done)
                    .onSubmit(addMember)
                Button("Ajouter", systemImage: "plus.circle.fill", action: addMember)
                    .labelStyle(.iconOnly)
                    .font(.title2)
                    .disabled(newMember.trimmed.isEmpty)
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
        }
    }

    private func memberLine(_ name: String, isOwner: Bool, onDelete: (() -> Void)? = nil) -> some View {
        HStack {
            Text(initials(of: name))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 32, height: 32)
                .background(Color.accentColor, in: .circle)
            Text(name)
            if isOwner { Text("administrateur").font(.caption).foregroundStyle(.secondary) }
            Spacer()
            if let onDelete {
                Button("Retirer", systemImage: "minus.circle", action: onDelete).labelStyle(.iconOnly).foregroundStyle(.red)
            }
        }
        .padding(12)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
    }

    private func addMember() {
        let name = newMember.trimmed
        guard !name.isEmpty else { return }
        otherMembers.append(name)
        newMember = ""
    }

    private var notificationStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            title("Des rappels au bon moment", "HomeFlow peut vous prévenir quand un élément doit être nettoyé, et vous envoyer chaque matin le programme du jour.")
            VStack(alignment: .leading, spacing: 14) {
                feature("bell", "Un rappel par élément", "À l'heure que vous choisissez.")
                feature("sun.horizon", "Un résumé quotidien", "« Aujourd'hui, 4 tâches sont prévues dans 3 pièces. »")
                feature("hand.tap", "Des actions rapides", "Nettoyé ou Reporter, directement depuis la notification.")
            }
            Text("Tout est créé sur votre iPhone. Vous pourrez modifier ces réglages à tout moment.")
                .font(.footnote).foregroundStyle(.secondary)
        }
    }

    private var roomsStep: some View {
        VStack(alignment: .leading, spacing: 20) {
            title("Vos pièces", "Choisissez les pièces de votre logement. Vous ajouterez ensuite les éléments à entretenir, avec des suggestions.")
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                ForEach(RoomTemplateLibrary.all) { template in
                    let selected = selectedRooms.contains(template.id)
                    Button {
                        if selected { selectedRooms.remove(template.id) } else { selectedRooms.insert(template.id) }
                    } label: {
                        HStack(spacing: 10) {
                            RoomIcon(symbol: template.systemImage, color: template.color, size: 32)
                            Text(template.name).font(.subheadline.weight(.medium)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.8)
                            Spacer(minLength: 0)
                        }
                        .padding(10)
                        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14).stroke(selected ? template.color.color : .clear, lineWidth: 2)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
        }
    }

    private func title(_ text: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text).font(.title.weight(.bold)).fontDesign(.rounded)
            Text(subtitle).foregroundStyle(.secondary)
        }
        .padding(.top, 12)
    }

    private func field(_ label: String, text: Binding<String>, prompt: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
            TextField(prompt, text: text)
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
        }
    }

    // MARK: - Navigation

    private var footer: some View {
        VStack(spacing: 10) {
            if step == .notifications {
                Button {
                    Task {
                        await notifications.requestAuthorization()
                        preferences.hasSeenNotificationPrimer = true
                        go()
                    }
                } label: {
                    Text("Activer les rappels").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                Button("Plus tard") {
                    preferences.hasSeenNotificationPrimer = true
                    go()
                }
                .buttonStyle(.glass)
                .controlSize(.large)
            } else {
                Button {
                    if step == .rooms { finish() } else { go() }
                } label: {
                    Text(step == .rooms ? "Commencer" : "Continuer").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.large)
                .disabled(step == .household && householdName.trimmed.isEmpty)
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 8)
    }

    private func go(back: Bool = false) {
        var next = step.rawValue + (back ? -1 : 1)
        // Pas d'étape « membres » en mode individuel.
        if Step(rawValue: next) == .members && mode == .solo { next += back ? -1 : 1 }
        // Autorisation déjà décidée : on saute l'explication.
        if Step(rawValue: next) == .notifications && notifications.authorization != .notDetermined { next += back ? -1 : 1 }
        guard let target = Step(rawValue: next) else { return }
        withAnimation(reduceMotion ? nil : .smooth) { step = target }
    }

    private func finish() {
        let name = householdName.trimmed.isEmpty ? (mode == .family ? "Notre maison" : "Mon logement") : householdName
        store.createHousehold(name: name, mode: mode, ownerName: firstName, additionalMembers: mode == .family ? otherMembers : [])
        for template in RoomTemplateLibrary.all where selectedRooms.contains(template.id) {
            store.addRoom(name: template.name, symbol: template.systemImage, color: template.color, templateID: template.id)
        }
        Task { await AppServices.shared.rescheduleNotifications() }
        if isAdditionalHousehold { dismiss() }
    }
}
