import HomeFlowCore
import SwiftUI

/// Icône de pièce : symbole sur une pastille teintée.
struct RoomIcon: View {
    var symbol: String
    var color: PaletteColor
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(color.color)
            .frame(width: size, height: size)
            .background(color.color.opacity(0.16), in: .rect(cornerRadius: size * 0.3))
            .accessibilityHidden(true)
    }
}

/// Avatar d'un membre : symbole choisi ou initiales.
struct MemberAvatar: View {
    var member: HomeSnapshot.MemberInfo
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            Circle().fill(member.color.color.opacity(member.isActive ? 1 : 0.35))
            if let symbol = member.avatarSymbol {
                Image(systemName: symbol)
                    .font(.system(size: size * 0.48, weight: .semibold))
            } else {
                Text(member.initials)
                    .font(.system(size: size * 0.4, weight: .semibold, design: .rounded))
            }
        }
        .foregroundStyle(.white)
        .frame(width: size, height: size)
        .accessibilityLabel(member.name)
    }
}

/// Pastille d'état (texte + symbole, jamais la couleur seule).
struct StatusBadge: View {
    var status: TaskStatus
    var text: String?

    var body: some View {
        Label(text ?? status.label, systemImage: status.symbol)
            .font(.caption.weight(.semibold))
            .foregroundStyle(status.color)
            .labelStyle(.titleAndIcon)
            .lineLimit(1)
    }
}

/// Anneau de progression.
struct ProgressRing: View {
    var progress: Double
    var lineWidth: CGFloat = 10
    var tint: Color = .green

    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(progress, 1)))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.smooth, value: progress)
        }
        .accessibilityElement()
        .accessibilityLabel("Progression")
        .accessibilityValue("\(Int((progress * 100).rounded())) %")
    }
}

/// Texte de responsable (mode famille).
struct ResponsibleLabel: View {
    @Environment(HomeStore.self) private var store
    var item: HomeSnapshot.ItemInfo

    var body: some View {
        if let snapshot = store.snapshot, snapshot.isFamily {
            switch item.evaluation.responsibility {
            case .member(let id):
                if let member = snapshot.member(id) {
                    HStack(spacing: 6) {
                        MemberAvatar(member: member, size: 20)
                        Text(member.name).font(.caption).foregroundStyle(.secondary)
                        if item.definition.assignmentMode == .rotation {
                            Image(systemName: "arrow.triangle.2.circlepath").font(.caption2).foregroundStyle(.secondary)
                                .accessibilityLabel("Rotation")
                        }
                    }
                }
            case .everyone:
                Label("Tout le monde", systemImage: "person.3").font(.caption).foregroundStyle(.secondary)
            case .unassigned:
                Label("Sans responsable", systemImage: "person.crop.circle.badge.questionmark").font(.caption).foregroundStyle(.orange)
            }
        }
    }
}

/// En-tête de section du contenu.
struct SectionTitle: View {
    var title: String
    var count: Int?
    var tint: Color = .primary

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.title3.weight(.semibold)).foregroundStyle(tint)
            if let count {
                Text("\(count)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .accessibilityAddTraits(.isHeader)
    }
}

/// Grille de choix d'icônes SF Symbols.
struct SymbolPicker: View {
    @Binding var selection: String
    var symbols: [String]
    var tint: Color

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 44), spacing: 10)], spacing: 10) {
            ForEach(symbols, id: \.self) { symbol in
                Button {
                    selection = symbol
                } label: {
                    Image(systemName: symbol)
                        .font(.title3)
                        .frame(width: 44, height: 44)
                        .foregroundStyle(selection == symbol ? .white : tint)
                        .background(selection == symbol ? tint : tint.opacity(0.12), in: .rect(cornerRadius: 12))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(symbol)
                .accessibilityAddTraits(selection == symbol ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

/// Choix d'une couleur de la palette.
struct ColorPalettePicker: View {
    @Binding var selection: PaletteColor

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 40), spacing: 12)], spacing: 12) {
            ForEach(PaletteColor.allCases) { color in
                Button {
                    selection = color
                } label: {
                    Circle()
                        .fill(color.color)
                        .frame(width: 34, height: 34)
                        .overlay {
                            if selection == color {
                                Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.white)
                            }
                        }
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(color.label)
                .accessibilityAddTraits(selection == color ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}
