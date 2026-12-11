import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Group {
            if case .required(let minimum) = model.updatePolicy {
                UpdateGateView(minimum: minimum, url: model.updateURL, message: model.backend.remoteConfig?.maintenanceMessage)
            } else if model.store.settings.hasCompletedOnboarding {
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
        .overlay(alignment: .top) {
            if case .recommended(let latest) = model.updatePolicy, model.session == nil {
                UpdateBanner(latest: latest, url: model.updateURL)
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = model.toast {
                ToastView(text: toast)
                    .padding(.bottom, 90)
                    .onTapGesture { withAnimation { model.toast = nil } }
                    .task(id: toast) {
                        try? await Task.sleep(for: .seconds(4))
                        withAnimation { if model.toast == toast { model.toast = nil } }
                    }
            }
        }
        .animation(.spring(duration: 0.35), value: model.toast)
        .fullScreenCover(item: $model.session) { session in
            WakeSessionView(session: session)
                .environment(model)
        }
        .sheet(item: $model.inviteSheet) { sheet in
            InvitePreviewView(code: sheet.code)
                .environment(model)
        }
        // Lien reçu avant la fin de l'onboarding ou avant la connexion : traité dès que possible.
        .onChange(of: model.store.settings.hasCompletedOnboarding) { _, done in if done { model.resumePendingLink() } }
        .onChange(of: model.backend.isSignedIn) { _, signedIn in
            if signedIn {
                model.resumePendingLink()
                Task { await model.flushPendingCompletions() }
            }
        }
    }
}

/// Conteneur plein écran d'une session de réveil.
struct WakeSessionView: View {
    @Environment(AppModel.self) private var model
    @Bindable var session: WakeSession

    var body: some View {
        ZStack {
            switch session.phase {
            case .live:
                LiveCompetitionView(session: session).transition(.opacity)
            case .mission:
                MissionRunnerView(session: session).transition(.move(edge: .trailing).combined(with: .opacity))
            case .result:
                ResultView(session: session).transition(.scale(scale: 0.92).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.45), value: session.phase)
    }
}
