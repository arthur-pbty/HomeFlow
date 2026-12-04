import HomeFlowCore
import SwiftUI
import UIKit

extension PaletteColor {
    /// Teinte adaptée au mode clair et au mode sombre.
    var color: Color {
        Color(uiColor: UIColor { traits in
            let dark = traits.userInterfaceStyle == .dark
            let (light, night) = self.components
            let c = dark ? night : light
            return UIColor(red: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }

    private var components: ((CGFloat, CGFloat, CGFloat), (CGFloat, CGFloat, CGFloat)) {
        switch self {
        case .sage: ((0.36, 0.55, 0.42), (0.52, 0.74, 0.58))
        case .ocean: ((0.15, 0.45, 0.62), (0.38, 0.66, 0.83))
        case .sky: ((0.25, 0.56, 0.78), (0.47, 0.72, 0.92))
        case .lavender: ((0.46, 0.42, 0.72), (0.66, 0.62, 0.90))
        case .plum: ((0.53, 0.30, 0.52), (0.76, 0.52, 0.75))
        case .rose: ((0.75, 0.33, 0.45), (0.92, 0.55, 0.65))
        case .coral: ((0.82, 0.42, 0.32), (0.95, 0.60, 0.50))
        case .amber: ((0.76, 0.52, 0.14), (0.93, 0.72, 0.36))
        case .sand: ((0.60, 0.50, 0.36), (0.80, 0.70, 0.55))
        case .slate: ((0.38, 0.44, 0.50), (0.60, 0.66, 0.72))
        }
    }
}

extension TaskStatus {
    /// Vert : à jour / fait · Orange : bientôt / aujourd'hui · Rouge : retard · Gris : désactivé.
    var color: Color {
        switch self {
        case .overdue: .red
        case .dueToday: .orange
        case .soon: .orange
        case .snoozed: .indigo
        case .upToDate: .green
        case .noDueDate, .disabled: .gray
        }
    }

    var symbol: String {
        switch self {
        case .overdue: "exclamationmark.circle.fill"
        case .dueToday: "circle.dotted.circle"
        case .soon: "clock"
        case .snoozed: "moon.zzz"
        case .upToDate: "checkmark.circle.fill"
        case .noDueDate: "circle.dashed"
        case .disabled: "pause.circle"
        }
    }
}

enum Metrics {
    static let cardRadius: CGFloat = 22
    static let rowRadius: CGFloat = 16
    static let gutter: CGFloat = 16
}

/// Fond de carte du contenu (pas de verre : les cartes sont du contenu).
struct CardBackground: ViewModifier {
    func body(content: Content) -> some View {
        content
            .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: Metrics.cardRadius))
    }
}

extension View {
    func card() -> some View { modifier(CardBackground()) }
}

enum Haptics {
    @MainActor static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    @MainActor static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}

enum Formatters {
    static func dueText(_ date: Date?, now: Date = Date()) -> String {
        RelativeDueFormatter().dueText(date, now: now)
    }

    static func pastText(_ date: Date?, now: Date = Date()) -> String {
        RelativeDueFormatter().pastText(date, now: now)
    }

    static func time(_ date: Date) -> String {
        date.formatted(date: .omitted, time: .shortened)
    }

    static func dayAndTime(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
    }

    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }

    static func reminder(_ time: ReminderTime) -> String {
        String(format: "%02d:%02d", time.hour, time.minute)
    }
}

extension ReminderTime {
    /// Conversion pour un `DatePicker` heure/minute.
    var asDate: Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    }

    init(date: Date) {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        self.init(hour: c.hour ?? 9, minute: c.minute ?? 0)
    }
}
