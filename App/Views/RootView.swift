import SwiftUI

/// Racine : parcours d'accueil, ou onglets Accueil / Pièces / Historique / Réglages.
struct RootView: View {
    @Environment(HomeStore.self) private var store
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        @Bindable var router = router
        Group {
            if store.snapshot == nil {
                OnboardingView()
            } else {
                TabView(selection: $router.selectedTab) {
                    Tab("Accueil", systemImage: "house", value: AppRouter.Tab.home) { HomeView() }
                    Tab("Pièces", systemImage: "square.grid.2x2", value: AppRouter.Tab.rooms) { RoomsView() }
                    Tab("Historique", systemImage: "clock.arrow.circlepath", value: AppRouter.Tab.history) { HistoryView() }
                    Tab("Réglages", systemImage: "gearshape", value: AppRouter.Tab.settings) { SettingsView() }
                }
                .tabBarMinimizeBehavior(.onScrollDown)
                .overlay(alignment: .bottom) {
                    UndoToast()
                        .padding(.bottom, 96)
                        .animation(reduceMotion ? nil : .smooth, value: router.undoCandidate)
                }
            }
        }
        .alert(store.lastError?.title ?? "", isPresented: Binding(get: { store.lastError != nil }, set: { if !$0 { store.lastError = nil } })) {
            Button("OK", role: .cancel) { store.lastError = nil }
        } message: {
            Text(store.lastError?.message ?? "")
        }
        .overlay(alignment: .top) {
            if store.isUsingFallbackStore {
                Label("Stockage indisponible : les modifications ne seront pas conservées. Redémarrez l'app.", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote.weight(.semibold))
                    .padding(12)
                    .background(.orange.opacity(0.9), in: .rect(cornerRadius: 12))
                    .foregroundStyle(.white)
                    .padding()
            }
        }
    }
}
