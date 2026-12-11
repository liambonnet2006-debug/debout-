import SwiftUI
import DeboutCore

struct OnboardingView: View {
    @Environment(AppModel.self) private var model
    @State private var page = 0
    @State private var showPaste = false

    var body: some View {
        ZStack {
            LinearGradient(colors: Theme.skyColors(), startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            TabView(selection: $page) {
                welcome.tag(0)
                permissions.tag(1)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
        }
    }

    private var welcome: some View {
        VStack(spacing: 20) {
            RoomSceneView(room: model.store.room,
                          players: [ScenePlayer(id: UUID(uuidString: "00000000-0000-0000-0000-000000000005")!, name: "Moi",
                                                avatar: model.store.avatar, state: .sleeping)],
                          background: Color(hex: "#FFD8A8"), interactive: false)
                .frame(height: 320)
                .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            Text("Debout").font(Theme.rounded(48, .heavy)).foregroundStyle(.white)
            Text("Le réveil devient une course.\nLe premier sorti du lit gagne.")
                .font(Theme.rounded(20, .bold)).foregroundStyle(.white).multilineTextAlignment(.center)
            Spacer()
            Button("C'est parti") { withAnimation { page = 1 } }
                .buttonStyle(ChunkyButtonStyle(color: .white, shadow: .black.opacity(0.2), foreground: Theme.sunrise))
            invitationEntry
        }
        .padding(24)
        .padding(.bottom, 30)
    }

    private var permissions: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Un vrai réveil").font(Theme.rounded(34, .heavy)).foregroundStyle(.white)
            permissionRow("alarm.waves.left.and.right.fill", "Alarmes",
                          "Pour sonner comme l'app Horloge : app fermée, mode silencieux ou Concentration.")
            permissionRow("camera.fill", "Caméra (plus tard)", "Demandée seulement si tu choisis une mission photo, QR ou squats.")
            permissionRow("figure.walk", "Mouvements (plus tard)", "Demandé pour les missions de marche et de secousse.")
            if AppConfig.isScreenTimeAvailable {
                permissionRow("lock.fill", "Screen Time (optionnel)", "Pour bloquer Instagram, TikTok, YouTube… jusqu'à ta mission.")
            }
            Spacer()
            Button("Autoriser les alarmes") {
                Task {
                    await model.alarmService.requestAuthorization()
                    model.store.settings.hasCompletedOnboarding = true
                }
            }
            .buttonStyle(ChunkyButtonStyle(color: .white, shadow: .black.opacity(0.2), foreground: Theme.sunrise))
        }
        .padding(24)
        .padding(.bottom, 30)
    }

    /// iOS ne transmet pas un lien à une app installée après coup depuis l'App Store :
    /// l'ami qui vient d'installer Debout recolle le lien (copié par la page d'invitation).
    @ViewBuilder private var invitationEntry: some View {
        if model.pendingLink != nil {
            Label("Invitation enregistrée : elle s'ouvrira à la fin de la configuration.", systemImage: "checkmark.seal.fill")
                .font(Theme.rounded(14, .bold)).foregroundStyle(.white)
        } else if showPaste {
            PasteCodeField()
                .padding(12)
                .background(.white.opacity(0.9), in: RoundedRectangle(cornerRadius: 16))
        } else {
            Button("J'ai reçu un lien d'invitation") { withAnimation { showPaste = true } }
                .font(Theme.rounded(15, .bold)).foregroundStyle(.white)
        }
    }

    private func permissionRow(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol).font(.system(size: 24, weight: .bold)).frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.rounded(17, .heavy))
                Text(text).font(Theme.rounded(14, .medium)).opacity(0.9)
            }
        }
        .foregroundStyle(.white)
    }
}
