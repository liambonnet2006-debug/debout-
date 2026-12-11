import SwiftUI
import DeboutCore

struct FriendsView: View {
    @Environment(AppModel.self) private var model
    enum Segment: String, CaseIterable { case friends = "Amis", competitions = "Défis", ranking = "Classement" }
    @State private var segment: Segment = .friends
    @State private var creating = false

    var body: some View {
        NavigationStack {
            Group {
                if !model.backend.isConfigured {
                    EmptyStateView(symbol: "server.rack", title: "Serveur non configuré",
                                   message: "Renseigne SUPABASE_HOST et SUPABASE_ANON_KEY dans Config/Secrets.xcconfig (voir README). Les réveils solo fonctionnent sans serveur.")
                } else if !model.backend.isSignedIn {
                    AuthView()
                } else {
                    ScrollView {
                        VStack(spacing: 16) {
                            Picker("", selection: $segment) {
                                ForEach(Segment.allCases, id: \.self) { Text($0.rawValue) }
                            }
                            .pickerStyle(.segmented)
                            switch segment {
                            case .friends: FriendsListSection()
                            case .competitions: CompetitionsSection(creating: $creating)
                            case .ranking: LeaderboardSection()
                            }
                        }
                        .padding(20)
                    }
                    .refreshable { await model.backend.refreshAll() }
                }
            }
            .background(Theme.background)
            .navigationTitle("Amis")
            .toolbar {
                if model.backend.isSignedIn {
                    Button { creating = true } label: { Image(systemName: "flag.checkered.circle.fill").font(.system(size: 22)) }
                        .accessibilityLabel("Nouveau défi")
                }
            }
            .sheet(isPresented: $creating) { CompetitionCreateView() }
        }
    }
}

// MARK: - Amis

struct FriendsListSection: View {
    @Environment(AppModel.self) private var model
    @State private var code = ""
    @State private var message: String?
    @State private var busy = false

    var body: some View {
        VStack(spacing: 16) {
            if let profile = model.backend.profile {
                Card {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Ton code ami").font(Theme.rounded(13, .bold)).foregroundStyle(.secondary)
                        HStack {
                            Text(FriendCode.formatted(profile.friendCode)).font(Theme.rounded(32, .heavy)).monospaced()
                            Spacer()
                            ShareLink(item: "Défie-moi au réveil sur Debout ! Mon code ami : \(FriendCode.formatted(profile.friendCode))") {
                                Image(systemName: "square.and.arrow.up").font(.system(size: 20, weight: .bold))
                            }
                        }
                    }
                }
            }
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Ajouter un ami").font(Theme.rounded(17, .heavy))
                    HStack {
                        TextField("XXXX-XXXX", text: $code)
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .font(Theme.rounded(20, .bold))
                            .padding(12)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                        Button {
                            Task { await add() }
                        } label: { Image(systemName: busy ? "hourglass" : "person.badge.plus").font(.system(size: 20, weight: .bold)) }
                            .buttonStyle(.borderedProminent)
                            .disabled(!FriendCode.isValid(code) || busy)
                    }
                    if let message { Text(message).font(Theme.rounded(13, .semibold)).foregroundStyle(.secondary) }
                }
            }

            if !model.backend.incomingRequests.isEmpty {
                SectionTitle(title: "Demandes reçues")
                ForEach(model.backend.incomingRequests) { req in
                    HStack {
                        AvatarBadge(avatar: req.profile?.displayAvatar ?? .seeded(req.friendship.requesterID), size: 40)
                        Text(req.profile?.username ?? "Joueur").font(Theme.rounded(16, .bold))
                        Spacer()
                        Button("Refuser") { Task { try? await model.backend.respond(to: req.friendship, accept: false) } }
                            .buttonStyle(.bordered)
                        Button("Accepter") { Task { try? await model.backend.respond(to: req.friendship, accept: true) } }
                            .buttonStyle(.borderedProminent)
                    }
                    .padding(14)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
                }
            }
            if !model.backend.outgoingRequests.isEmpty {
                Text("\(model.backend.outgoingRequests.count) invitation(s) envoyée(s) en attente")
                    .font(Theme.rounded(13, .semibold)).foregroundStyle(.secondary)
            }

            SectionTitle(title: "Mes amis")
            if model.backend.friends.isEmpty {
                EmptyStateView(symbol: "person.2", title: "Pas encore d'amis", message: "Partage ton code et ajoute celui de tes amis.")
            }
            ForEach(model.backend.friends) { friend in
                NavigationLink {
                    FriendDetailView(friend: friend)
                } label: {
                    HStack(spacing: 12) {
                        AvatarBadge(avatar: friend.displayAvatar, size: 44)
                        VStack(alignment: .leading) {
                            Text(friend.username).font(Theme.rounded(16, .heavy))
                            if let row = model.backend.leaderboard.first(where: { $0.userID == friend.id }) {
                                Text("\(row.wins) victoire(s) · \(row.rounds) manche(s)").font(Theme.rounded(12, .semibold)).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .padding(14)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func add() async {
        busy = true
        defer { busy = false }
        do {
            let f = try await model.backend.addFriend(code: code)
            message = f.status == .accepted ? "Vous êtes maintenant amis ! 🎉" : "Invitation envoyée."
            code = ""
            Haptics.success()
        } catch {
            message = error.localizedDescription
            Haptics.error()
        }
    }
}

struct FriendDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let friend: Profile
    @State private var confirmRemove = false

    var body: some View {
        let row = model.backend.leaderboard.first { $0.userID == friend.id }
        ScrollView {
            VStack(spacing: 16) {
                RoomSceneView(room: friend.room ?? RoomConfig(),
                              players: [ScenePlayer(id: friend.id, name: friend.username, avatar: friend.displayAvatar, state: .idle)])
                    .frame(height: 260)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                Text(friend.username).font(Theme.rounded(28, .heavy))
                XPBar(level: Level.from(xp: friend.xp))
                LazyVGrid(columns: [GridItem(), GridItem()], spacing: 12) {
                    StatTile(value: "\(row?.wins ?? 0)", label: "Victoires", symbol: "trophy.fill", color: Theme.amber)
                    StatTile(value: "\(row?.rounds ?? 0)", label: "Manches jouées", symbol: "flag.checkered")
                    StatTile(value: "\(Int((row?.entry.winRate ?? 0) * 100)) %", label: "Taux de victoire", symbol: "chart.line.uptrend.xyaxis", color: Theme.mint)
                    StatTile(value: "\(row?.completions ?? 0)", label: "Missions réussies", symbol: "checkmark.seal.fill", color: Theme.success)
                }
                Button("Retirer de mes amis", role: .destructive) { confirmRemove = true }.padding(.top)
            }
            .padding(20)
        }
        .background(Theme.background)
        .confirmationDialog("Retirer \(friend.username) ?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Retirer", role: .destructive) { Task { try? await model.backend.removeFriend(friend.id); dismiss() } }
        }
    }
}

// MARK: - Défis

struct CompetitionsSection: View {
    @Environment(AppModel.self) private var model
    @Binding var creating: Bool
    @State private var error: String?

    var body: some View {
        VStack(spacing: 14) {
            if let error { ErrorBanner(message: error) }
            if !model.backend.invites.isEmpty {
                SectionTitle(title: "Invitations")
                ForEach(model.backend.invites) { invite in
                    Card {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(invite.competition.title).font(Theme.rounded(18, .heavy))
                            HStack {
                                Pill(text: invite.competition.timeString, symbol: "alarm")
                                Pill(text: Weekday.summary(invite.competition.weekdaySet), symbol: "calendar", color: Theme.indigo)
                                Pill(text: invite.competition.mode.title, symbol: invite.competition.mode.symbol, color: Theme.mint)
                            }
                            Text("Mission : " + (invite.assignedMission ?? invite.competition.mission).summary)
                                .font(Theme.rounded(13, .semibold)).foregroundStyle(.secondary)
                            HStack {
                                Button("Refuser") { Task { try? await model.backend.respond(to: invite, accept: false) } }
                                    .buttonStyle(.chunkySecondary)
                                Button("Rejoindre") {
                                    Task {
                                        do {
                                            var personal = invite.competition.mission
                                            personal.referenceID = model.references.resolve(for: personal)?.id
                                            try await model.acceptInvite(invite, personalMission: personal)
                                        } catch { self.error = error.localizedDescription }
                                    }
                                }
                                .buttonStyle(.chunky)
                            }
                        }
                    }
                }
            }
            SectionTitle(title: "Mes défis", action: ("Créer", { creating = true }))
            if model.backend.competitions.isEmpty {
                EmptyStateView(symbol: "flag.checkered", title: "Aucun défi", message: "Crée un défi et invite tes amis à se réveiller à la même heure.")
            }
            ForEach(model.backend.competitions) { c in
                NavigationLink { CompetitionDetailView(competition: c) } label: {
                    HStack(spacing: 14) {
                        Text(c.timeString).font(Theme.rounded(30, .heavy)).monospacedDigit()
                        VStack(alignment: .leading, spacing: 4) {
                            Text(c.title).font(Theme.rounded(16, .heavy))
                            Text("\(c.mode.title) · \((c.members ?? []).filter { $0.status == .accepted }.count) joueur(s)")
                                .font(Theme.rounded(12, .semibold)).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                    .padding(16)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

struct CompetitionDetailView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let competition: Competition
    @State private var rounds: [Round] = []
    @State private var confirmLeave = false

    var body: some View {
        List {
            Section("Réglages") {
                LabeledContent("Heure", value: competition.timeString)
                LabeledContent("Jours", value: Weekday.summary(competition.weekdaySet))
                LabeledContent("Mode", value: competition.mode.title)
                LabeledContent("Mission", value: competition.mission.summary)
            }
            Section("Participants") {
                ForEach(competition.members ?? []) { m in
                    HStack {
                        AvatarBadge(avatar: m.profile?.avatar ?? .seeded(m.userID), size: 32)
                        Text(m.profile?.username ?? "?")
                        Spacer()
                        Text(m.status == .accepted ? "A rejoint" : m.status == .invited ? "En attente" : "A refusé")
                            .foregroundStyle(m.status == .accepted ? Theme.success : .secondary)
                    }
                }
            }
            Section("Anciennes manches") {
                if rounds.isEmpty { Text("Aucune manche jouée pour l'instant.").foregroundStyle(.secondary) }
                ForEach(rounds) { round in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(round.alarmAt.formatted(date: .complete, time: .shortened)).font(Theme.rounded(14, .heavy))
                        ForEach(CompetitionRules.liveRanking((round.results ?? []).map(\.asParticipant))) { p in
                            HStack {
                                Text(p.rank.map { "\($0)." } ?? "–").frame(width: 24, alignment: .leading)
                                Text(p.username)
                                if p.rank == 1 { Image(systemName: "crown.fill").foregroundStyle(Theme.amber) }
                                Spacer()
                                Text(p.completedAt.map { "\(Int($0.timeIntervalSince(round.alarmAt)) / 60) min" } ?? p.status.title)
                                    .foregroundStyle(.secondary)
                            }
                            .font(Theme.rounded(13, .semibold))
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            Section {
                Button("Quitter le défi", role: .destructive) { confirmLeave = true }
            }
        }
        .navigationTitle(competition.title)
        .task { rounds = (try? await model.backend.history(of: competition.id)) ?? [] }
        .confirmationDialog("Quitter ce défi ?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Quitter", role: .destructive) { Task { try? await model.leave(competition); dismiss() } }
        }
    }
}

// MARK: - Classement

struct LeaderboardSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let rows = LeaderboardEntry.ranked(model.backend.leaderboard.map(\.entry))
        VStack(spacing: 10) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { i, e in
                let avatar = model.backend.leaderboard.first { $0.userID == e.userID }?.avatar ?? .seeded(e.userID)
                HStack(spacing: 12) {
                    Text(i < 3 ? ["🥇", "🥈", "🥉"][i] : "\(i + 1)").font(Theme.rounded(22, .heavy)).frame(width: 36)
                    AvatarBadge(avatar: avatar, size: 40)
                    VStack(alignment: .leading) {
                        Text(e.username + (e.userID == model.backend.userID ? " (moi)" : "")).font(Theme.rounded(16, .heavy))
                        Text("\(e.wins) V · \(e.rounds) manches · \(Int(e.winRate * 100)) %").font(Theme.rounded(12, .semibold)).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(e.xp) XP").font(Theme.rounded(14, .heavy)).foregroundStyle(Theme.sunrise)
                }
                .padding(14)
                .background(e.userID == model.backend.userID ? Theme.sunrise.opacity(0.1) : Theme.card, in: RoundedRectangle(cornerRadius: 18))
            }
            Text("XP de compétition, calculée par le serveur.").font(.footnote).foregroundStyle(.secondary)
        }
        .task { await model.backend.refreshLeaderboard() }
    }
}
