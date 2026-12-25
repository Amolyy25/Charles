import SwiftUI

@main
struct CharlesApp: App {
    @State private var model = AppModel.shared
    @Environment(\.scenePhase) private var scenePhase

    init() { AppModel.shared.registerBackgroundTask() }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .task { await model.reload(); await model.updateOnLaunchIfNeeded() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { Task { await model.reload() } }
                    if phase == .background { model.scheduleBackgroundRefresh() }
                }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Group {
            if model.onboardingDone {
                MainTabs()
            } else {
                OnboardingView()
            }
        }
        .toastHost(model.toast)
        .tint(Palette.accent)
    }
}

struct MainTabs: View {
    var body: some View {
        TabView {
            NavigationStack { HomeView() }
                .tabItem { Label("Accueil", systemImage: "house.fill") }
            NavigationStack { CheckView() }
                .tabItem { Label("Vérifier", systemImage: "magnifyingglass") }
            NavigationStack { CoursesView() }
                .tabItem { Label("Cours", systemImage: "book.fill") }
            NavigationStack { HistoryView() }
                .tabItem { Label("Historique", systemImage: "clock.arrow.circlepath") }
            NavigationStack { SettingsView() }
                .tabItem { Label("Réglages", systemImage: "gearshape.fill") }
        }
    }
}
