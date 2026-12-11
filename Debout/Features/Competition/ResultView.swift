import SwiftUI
import DeboutCore

/// Écran de victoire ou de défaite.
struct ResultView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Bindable var session: WakeSession
    @State private var appeared = false

    private var result: WakeSession.Result? { session.result }
    private var isCompetition: Bool { (result?.participants ?? 1) > 1 }
    private var isWin: Bool { isCompetition && result?.rank == 1 }

    var body: some View {
        ZStack {
            (isCompetition && !isWin ? Theme.nightGradient : LinearGradient(colors: [Theme.amber, Theme.sunrise], startPoint: .top, endPoint: .bottom))
                .ignoresSafeArea()
            VStack(spacing: 18) {
                RoomSceneView(room: model.store.room,
                              players: [ScenePlayer(id: UUID(uuidString: "00000000-0000-0000-0000-000000000002")!, name: "Moi",
                                                    avatar: model.store.avatar,
                                                    state: (isCompetition && !isWin) ? .defeated : .celebrating)],
                              background: isCompetition && !isWin ? Theme.nightSoft : Color(hex: "#FFD8A8"), interactive: false)
                    .frame(height: 280)
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .padding(.horizontal, 20)

                Text(title).font(Theme.rounded(34, .heavy)).foregroundStyle(.white).multilineTextAlignment(.center)
                    .scaleEffect(appeared ? 1 : 0.6).opacity(appeared ? 1 : 0)
                Text(subtitle).font(Theme.rounded(16, .semibold)).foregroundStyle(.white.opacity(0.9)).multilineTextAlignment(.center)

                HStack(spacing: 12) {
                    if let rank = result?.rank, isCompetition {
                        ResultChip(value: "\(rank)/\(result?.participants ?? 1)", label: "Rang")
                    }
                    if let d = result?.duration {
                        ResultChip(value: "\(Int(d) / 60):\(String(format: "%02d", Int(d) % 60))", label: "Temps")
                    }
                    if !session.isPractice { ResultChip(value: "+\(result?.xpGained ?? 0)", label: "XP") }
                }
                if let level = result?.newLevel {
                    Text("🎉 Niveau \(level) atteint !").font(Theme.rounded(18, .heavy)).foregroundStyle(.white)
                }
                if let unlocked = result?.unlocked, !unlocked.isEmpty {
                    Text("Débloqué : " + unlocked.joined(separator: ", ")).font(Theme.rounded(14, .bold)).foregroundStyle(.white)
                }
                if let w = session.warning { ErrorBanner(message: w).padding(.horizontal, 20) }
                Spacer()
                Button("Continuer") { dismiss(); model.closeSession() }
                    .buttonStyle(ChunkyButtonStyle(color: .white, shadow: .black.opacity(0.2), foreground: Theme.sunrise))
                    .padding(.horizontal, 20)
            }
            .padding(.vertical, 20)
        }
        .onAppear {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.6).delay(0.2)) { appeared = true }
            if isWin || !isCompetition { Haptics.success() } else { Haptics.thud() }
        }
    }

    private var title: String {
        if session.isPractice { return "Entraînement réussi !" }
        if !isCompetition { return "Debout ! ☀️" }
        return isWin ? "Victoire ! 🏆" : "Perdu cette fois…"
    }

    private var subtitle: String {
        if session.isPractice { return "Ta mission fonctionne. Demain matin, ce sera pour de vrai." }
        if !isCompetition { return "Mission validée. Ta série continue : \(model.stats.currentStreak) jour(s)." }
        if isWin { return "Tu es sorti du lit avant tout le monde." }
        return "\(result?.winnerName ?? "Un ami") a été plus rapide. Revanche demain ?"
    }
}

private struct ResultChip: View {
    let value: String
    let label: String
    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(Theme.rounded(22, .heavy))
            Text(label).font(Theme.rounded(12, .bold)).opacity(0.85)
        }
        .foregroundStyle(.white)
        .frame(minWidth: 84)
        .padding(.vertical, 10)
        .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
