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
        .gemCelebrationHost(model.gems)
        .tint(Palette.accent)
        .fontDesign(Appearance.shared.theme.text.fontDesign)
        .onChange(of: model.onboardingDone) { _, done in if done { model.gems.celebrate(after: .seconds(0.8)) } }
    }
}

struct MainTabs: View {
    private enum Tab { case home, check, courses, history, settings }

    @Environment(AppModel.self) private var model
    @State private var tab = Tab.home

    var body: some View {
        TabView(selection: $tab) {
            NavigationStack { HomeView() }
                .tabItem { Label("Accueil", systemImage: "house.fill") }
                .tag(Tab.home)
            NavigationStack { CheckView() }
                .tabItem { Label("Vérifier", systemImage: "magnifyingglass") }
                .tag(Tab.check)
            NavigationStack { CoursesView() }
                .tabItem { Label("Cours", systemImage: "book.fill") }
                .tag(Tab.courses)
            NavigationStack { HistoryView() }
                .tabItem { Label("Historique", systemImage: "clock.arrow.circlepath") }
                .tag(Tab.history)
            NavigationStack { SettingsView() }
                .tabItem { Label("Réglages", systemImage: "gearshape.fill") }
                .tag(Tab.settings)
        }
        .onChange(of: tab) { model.gems.celebrate(after: .seconds(0.3)) }
    }
}
