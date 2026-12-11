import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            if model.store.settings.hasCompletedOnboarding {
                TabView(selection: $model.tab) {
                    Tab("Accueil", systemImage: "sun.horizon.fill", value: AppTab.home) { HomeView() }
                    Tab("Réveils", systemImage: "alarm.fill", value: AppTab.alarms) { AlarmListView() }
                    Tab("Chambre", systemImage: "bed.double.fill", value: AppTab.room) { RoomView() }
                    Tab("Amis", systemImage: "person.2.fill", value: AppTab.friends) { FriendsView() }
                    Tab("Profil", systemImage: "person.crop.circle.fill", value: AppTab.profile) { ProfileView() }
                }
            } else {
                OnboardingView()
            }
        }
        .fullScreenCover(item: $model.session) { session in
            WakeSessionView(session: session)
                .environment(model)
        }
    }
}

/// Conteneur plein écran d'une session de réveil.
struct WakeSessionView: View {
    @Environment(AppModel.self) private var model
    @Bindable var session: WakeSession

    var body: some View {
        switch session.phase {
        case .live:
            LiveCompetitionView(session: session)
        case .mission:
            MissionRunnerView(session: session)
        case .result:
            ResultView(session: session)
        }
    }
}
