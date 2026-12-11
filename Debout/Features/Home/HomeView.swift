import SwiftUI
import DeboutCore

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var now = Date()
    @State private var creatingAlarm = false
    @State private var creatingChallenge = false
    private let ticker = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    hero
                    if model.alarmService.reliability != .systemAlarm { ReliabilityBanner() }
                    if !model.backend.invites.isEmpty { invitesBanner }
                    statsRow
                    actions
                    if !model.backend.competitions.isEmpty { competitionsPreview }
                }
                .padding(20)
            }
            .background(Theme.background)
            .navigationTitle(greeting)
            .sheet(isPresented: $creatingAlarm) { AlarmEditorView(alarm: WakeAlarm(), isNew: true) }
            .sheet(isPresented: $creatingChallenge) { CompetitionCreateView() }
            .onReceive(ticker) { now = $0 }
        }
    }

    private var greeting: String {
        switch Calendar.current.component(.hour, from: now) {
        case 5..<12: "Bonjour ☀️"
        case 12..<18: "Bon après-midi"
        case 18..<22: "Bonsoir 🌙"
        default: "Bonne nuit 😴"
        }
    }

    private var hero: some View {
        let next = model.nextAlarm
        let sleeping = next.map { $0.date.timeIntervalSince(now) < 10 * 3600 } ?? false
        return ZStack(alignment: .bottomLeading) {
            RoomSceneView(room: model.store.room,
                          players: [ScenePlayer(id: model.backend.userID ?? UUID(uuidString: "00000000-0000-0000-0000-000000000003")!,
                                                name: "Moi", avatar: model.store.avatar, state: sleeping ? .sleeping : .idle)],
                          background: Theme.skyColors(for: now).first ?? Theme.cream)
                .frame(height: 300)
            VStack(alignment: .leading, spacing: 4) {
                if let next {
                    Text("Prochain réveil").font(Theme.rounded(13, .bold)).opacity(0.8)
                    Text(next.alarm.timeString).font(Theme.rounded(48, .heavy)).monospacedDigit()
                    Text("\(AlarmSchedule.countdownText(from: now, to: next.date)) · \(next.alarm.mission.summary)")
                        .font(Theme.rounded(14, .semibold))
                } else {
                    Text("Aucun réveil programmé").font(Theme.rounded(20, .heavy))
                    Text("Crée ton premier réveil ci-dessous.").font(Theme.rounded(14, .semibold))
                }
            }
            .foregroundStyle(.white)
            .shadow(color: .black.opacity(0.35), radius: 6)
            .padding(18)
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private var invitesBanner: some View {
        Button {
            model.tab = .friends
        } label: {
            Label("\(model.backend.invites.count) invitation(s) à un défi", systemImage: "envelope.badge.fill")
                .font(Theme.rounded(16, .heavy))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
                .background(Theme.mint.opacity(0.18), in: RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }

    private var statsRow: some View {
        let stats = model.stats
        return VStack(spacing: 12) {
            Card { XPBar(level: stats.level) }
            HStack(spacing: 12) {
                StatTile(value: "\(stats.currentStreak)", label: "Série (jours)", symbol: "flame.fill", color: Theme.sunrise)
                StatTile(value: "\(stats.wins)", label: "Victoires", symbol: "trophy.fill", color: Theme.amber)
                StatTile(value: "\(Int(stats.successRate * 100)) %", label: "Réussite", symbol: "checkmark.seal.fill", color: Theme.success)
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 12) {
            Button { creatingAlarm = true } label: { Label("Réveil", systemImage: "alarm.fill") }
                .buttonStyle(.chunky)
            Button { creatingChallenge = true } label: { Label("Défier", systemImage: "flag.checkered") }
                .buttonStyle(.chunkyIndigo)
                .disabled(!model.backend.isSignedIn)
        }
    }

    private var competitionsPreview: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionTitle(title: "Mes défis", action: ("Tout voir", { model.tab = .friends }))
            ForEach(model.backend.competitions.prefix(3)) { c in
                HStack {
                    Text(c.timeString).font(Theme.rounded(22, .heavy)).monospacedDigit()
                    Text(c.title).font(Theme.rounded(15, .bold))
                    Spacer()
                    HStack(spacing: -10) {
                        ForEach((c.members ?? []).filter { $0.status == .accepted }.prefix(4)) { m in
                            AvatarBadge(avatar: m.profile?.avatar ?? .seeded(m.userID), size: 30)
                                .overlay(Circle().stroke(Theme.card, lineWidth: 2))
                        }
                    }
                }
                .padding(14)
                .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
            }
        }
    }
}
