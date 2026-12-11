import SwiftUI
import DeboutCore

struct ProfileView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let stats = model.stats
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    HStack(spacing: 16) {
                        AvatarBadge(avatar: model.store.avatar, size: 76)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(model.backend.profile?.username ?? "Joueur solo").font(Theme.rounded(26, .heavy))
                            Text(stats.level.title).font(Theme.rounded(15, .bold)).foregroundStyle(Theme.sunrise)
                        }
                        Spacer()
                    }
                    Card { XPBar(level: stats.level) }
                    LazyVGrid(columns: [GridItem(), GridItem()], spacing: 12) {
                        StatTile(value: "\(stats.wins)", label: "Victoires", symbol: "trophy.fill", color: Theme.amber)
                        StatTile(value: "\(stats.losses)", label: "Défaites", symbol: "xmark.circle.fill", color: Theme.danger)
                        StatTile(value: "\(Int(stats.successRate * 100)) %", label: "Réveils réussis", symbol: "checkmark.seal.fill", color: Theme.success)
                        StatTile(value: "\(Int(stats.winRate * 100)) %", label: "Taux de victoire", symbol: "percent", color: Theme.mint)
                        StatTile(value: "\(stats.currentStreak) j", label: "Série actuelle", symbol: "flame.fill")
                        StatTile(value: "\(stats.bestStreak) j", label: "Meilleure série", symbol: "star.fill", color: Theme.indigo)
                    }
                    if let avg = stats.averageTimeToComplete {
                        Card {
                            Label("Temps moyen pour sortir du lit : \(Int(avg) / 60) min \(Int(avg) % 60) s", systemImage: "stopwatch.fill")
                                .font(Theme.rounded(15, .bold))
                        }
                    }
                    SectionTitle(title: "Historique")
                    if model.store.records.isEmpty {
                        EmptyStateView(symbol: "clock.arrow.circlepath", title: "Pas encore d'historique", message: "Tes réveils apparaîtront ici.")
                    }
                    ForEach(model.store.records.sorted { $0.alarmAt > $1.alarmAt }.prefix(50)) { r in
                        HistoryRow(record: r)
                    }
                }
                .padding(20)
            }
            .background(Theme.background)
            .navigationTitle("Profil")
            .toolbar {
                NavigationLink { SettingsView() } label: { Image(systemName: "gearshape.fill") }
                    .accessibilityLabel("Paramètres")
            }
        }
    }
}

struct HistoryRow: View {
    let record: WakeRecord

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 22, weight: .bold)).foregroundStyle(color).frame(width: 30)
            VStack(alignment: .leading, spacing: 3) {
                Text(record.alarmAt.formatted(.dateTime.weekday(.wide).day().month().hour().minute()))
                    .font(Theme.rounded(15, .heavy))
                Text(detail).font(Theme.rounded(12, .semibold)).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 16))
    }

    private var icon: String {
        if record.isWin { return "trophy.fill" }
        if record.isSuccess { return "checkmark.circle.fill" }
        return "xmark.circle.fill"
    }

    private var color: Color {
        if record.isWin { return Theme.amber }
        return record.isSuccess ? Theme.success : Theme.danger
    }

    private var detail: String {
        var parts = [record.mission.summary]
        if let t = record.timeToComplete { parts.append("debout en \(Int(t) / 60) min \(Int(t) % 60) s") } else { parts.append("raté") }
        if record.isCompetition, let rank = record.rank { parts.append("\(rank)ᵉ/\(record.participants)") }
        if let title = record.competitionTitle { parts.append(title) }
        return parts.joined(separator: " · ")
    }
}
