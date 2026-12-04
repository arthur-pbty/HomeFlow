import BackgroundTasks
import SwiftData
import SwiftUI

@main
struct HomeFlowApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.scenePhase) private var scenePhase

    private let services = AppServices.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(services)
                .environment(services.store)
                .environment(services.router)
                .environment(services.preferences)
                .environment(services.notifications)
                .environment(services.sync)
                .onOpenURL { services.router.handle(url: $0) }
        }
        .modelContainer(services.container)
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                Task { await services.becameActive() }
            case .background:
                BackgroundRefresh.schedule()
            default:
                break
            }
        }
        .backgroundTask(.appRefresh(BackgroundRefresh.identifier)) {
            await AppServices.shared.backgroundRefresh()
            BackgroundRefresh.schedule()
        }
    }
}

/// Rafraîchissement en arrière-plan (nouvelle journée, plan de rappels glissant).
enum BackgroundRefresh {
    nonisolated static let identifier = "fr.arthurp.homeflow.refresh"

    nonisolated static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 4 * 3_600)
        try? BGTaskScheduler.shared.submit(request)
    }
}
