import Foundation
import Supabase
import DeboutCore

/// Accès Supabase : authentification, profils, amis, compétitions, manches en direct.
/// Toute la logique sensible (rang, vainqueur, XP) est calculée côté serveur.
@MainActor
@Observable
final class BackendService {
    private(set) var userID: UUID?
    private(set) var profile: Profile?
    private(set) var friends: [Profile] = []
    private(set) var incomingRequests: [IncomingRequest] = []
    private(set) var outgoingRequests: [Friendship] = []
    private(set) var competitions: [Competition] = []
    private(set) var invites: [CompetitionInvite] = []
    private(set) var leaderboard: [LeaderboardRow] = []
    private(set) var remoteConfig: RemoteAppConfig?
    private(set) var isLoading = false
    /// Vrai après un chargement réussi des compétitions (évite de supprimer des réveils
    /// à cause d'une simple erreur réseau).
    private(set) var competitionsLoaded = false

    @ObservationIgnored let client: SupabaseClient?
    @ObservationIgnored private var authTask: Task<Void, Never>?

    var isConfigured: Bool { client != nil }
    var isSignedIn: Bool { userID != nil }

    init() {
        if let url = AppConfig.supabaseURL, let key = AppConfig.supabaseAnonKey, !AppConfig.isSecretKey(key) {
            client = SupabaseClient(supabaseURL: url, supabaseKey: key)
        } else {
            client = nil
        }
        authTask = Task { [weak self] in
            guard let client = self?.client else { return }
            for await (_, session) in client.auth.authStateChanges {
                guard let self else { return }
                let newID = session?.user.id
                if newID != self.userID {
                    self.userID = newID
                    if newID != nil { await self.refreshAll() } else { self.clear() }
                }
            }
        }
    }

    private func api() throws -> SupabaseClient {
        guard let client else { throw BackendError.notConfigured }
        return client
    }

    private func me() throws -> UUID {
        guard let userID else { throw BackendError.notSignedIn }
        return userID
    }

    /// Exécute un appel et traduit les erreurs SQL en messages lisibles.
    @discardableResult
    private func call<T>(_ work: () async throws -> T) async throws -> T {
        do { return try await work() } catch let error as PostgrestError {
            throw BackendError.server(error.message)
        } catch let error as URLError where [.notConnectedToInternet, .networkConnectionLost, .timedOut,
                                             .cannotFindHost, .cannotConnectToHost, .dataNotAllowed].contains(error.code) {
            throw BackendError.offline
        }
    }

    private func clear() {
        profile = nil; friends = []; incomingRequests = []; outgoingRequests = []
        competitions = []; invites = []; leaderboard = []
        competitionsLoaded = false
    }

    // MARK: - Authentification

    /// Inscription. Retourne `false` si une confirmation par e-mail est requise.
    func signUp(email: String, password: String, username: String) async throws -> Bool {
        let response = try await api().auth.signUp(email: email, password: password, data: ["username": .string(username)])
        guard let session = response.session else { return false }
        await didSignIn(session.user.id)
        return true
    }

    func signIn(email: String, password: String) async throws {
        let session = try await api().auth.signIn(email: email, password: password)
        await didSignIn(session.user.id)
    }

    /// Met l'état à jour sans attendre l'événement asynchrone `authStateChanges`.
    private func didSignIn(_ id: UUID) async {
        guard userID != id else { return }
        userID = id
        await refreshAll()
    }

    func signOut() async {
        try? await client?.auth.signOut()
    }

    // MARK: - Profil

    func refreshAll() async {
        isLoading = true
        defer { isLoading = false }
        async let a: Void = refreshProfile()
        async let b: Void = refreshFriends()
        async let c: Void = refreshCompetitions()
        async let d: Void = refreshLeaderboard()
        _ = await (a, b, c, d)
    }

    func refreshProfile() async {
        guard let client, let userID else { return }
        profile = try? await client.from("profiles").select().eq("id", value: userID).single().execute().value
    }

    struct ProfileUpdate: Encodable {
        var username: String?
        var avatar: AvatarConfig?
        var room: RoomConfig?
    }

    func updateProfile(username: String? = nil, avatar: AvatarConfig? = nil, room: RoomConfig? = nil) async throws {
        let uid = try me()
        try await call {
            try await api().from("profiles").update(ProfileUpdate(username: username, avatar: avatar, room: room))
                .eq("id", value: uid).execute()
        }
        await refreshProfile()
    }

    // MARK: - Amis

    func refreshFriends() async {
        guard let client, let uid = userID else { return }
        do {
            let links: [Friendship] = try await client.from("friendships").select().execute().value
            let ids = Array(Set(links.map { $0.otherID(me: uid) }))
            let profiles: [Profile] = ids.isEmpty ? [] :
                try await client.from("profiles").select().in("id", values: ids.map(\.uuidString)).execute().value
            let byID = Dictionary(uniqueKeysWithValues: profiles.map { ($0.id, $0) })
            friends = links.filter { $0.status == .accepted }.compactMap { byID[$0.otherID(me: uid)] }
                .sorted { $0.username.localizedCaseInsensitiveCompare($1.username) == .orderedAscending }
            incomingRequests = links.filter { $0.status == .pending && $0.addresseeID == uid }.map { IncomingRequest(friendship: $0, profile: byID[$0.requesterID]) }
            outgoingRequests = links.filter { $0.status == .pending && $0.requesterID == uid }
        } catch {
            print("refreshFriends: \(error)")
        }
    }

    func addFriend(code: String) async throws -> Friendship {
        let f: Friendship = try await call {
            try await api().rpc("add_friend_by_code", params: ["p_code": FriendCode.normalize(code)]).execute().value
        }
        await refreshFriends()
        return f
    }

    struct RespondParams: Encodable { let p_request: UUID; let p_accept: Bool }

    func respond(to request: Friendship, accept: Bool) async throws {
        try await call { try await api().rpc("respond_friend_request", params: RespondParams(p_request: request.id, p_accept: accept)).execute() }
        await refreshFriends()
    }

    func removeFriend(_ id: UUID) async throws {
        try await call { try await api().rpc("remove_friend", params: ["p_friend": id]).execute() }
        await refreshFriends()
    }

    // MARK: - Compétitions

    func refreshCompetitions() async {
        guard let client, let uid = userID else { return }
        do {
            let all: [Competition] = try await client.from("competitions")
                .select("*, competition_members(*, profiles!competition_members_user_id_fkey(username, avatar))")
                .eq("is_active", value: true)
                .order("created_at", ascending: false)
                .execute().value
            competitions = all.filter { !$0.isCancelled }.filter { c in c.members?.contains { $0.userID == uid && $0.status == .accepted } ?? false }
            let pending: [CompetitionInvite] = try await client.from("competition_members")
                .select("competition_id, status, assigned_mission, competitions(*)")
                .eq("user_id", value: uid)
                .eq("status", value: "invited")
                .execute().value
            invites = pending.filter { !$0.competition.isCancelled }
            competitionsLoaded = true
        } catch {
            print("refreshCompetitions: \(error)")
        }
    }

    struct CreateCompetitionParams: Encodable {
        let p_title: String
        let p_mode: CompetitionMode
        let p_hour: Int
        let p_minute: Int
        let p_weekdays: [Int]
        let p_mission: MissionConfig
        let p_timezone: String
        let p_invitees: [UUID]
        let p_assigned: [String: MissionConfig]
    }

    func createCompetition(title: String, mode: CompetitionMode, hour: Int, minute: Int, weekdays: Set<Weekday>,
                           mission: MissionConfig, invitees: [UUID], assigned: [UUID: MissionConfig]) async throws -> UUID {
        let params = CreateCompetitionParams(
            p_title: title, p_mode: mode, p_hour: hour, p_minute: minute,
            p_weekdays: weekdays.map(\.rawValue).sorted(), p_mission: mission,
            p_timezone: TimeZone.current.identifier, p_invitees: invitees,
            p_assigned: Dictionary(uniqueKeysWithValues: assigned.map { ($0.key.uuidString.lowercased(), $0.value) }))
        let id: UUID = try await call { try await api().rpc("create_competition", params: params).execute().value }
        await refreshCompetitions()
        return id
    }

    struct InviteResponseParams: Encodable { let p_competition: UUID; let p_accept: Bool }

    func respond(to invite: CompetitionInvite, accept: Bool) async throws {
        try await call {
            try await api().rpc("respond_competition_invite", params: InviteResponseParams(p_competition: invite.competitionID, p_accept: accept)).execute()
        }
        await refreshCompetitions()
    }

    func leave(_ competition: Competition) async throws {
        try await call { try await api().rpc("leave_competition", params: ["p_competition": competition.id]).execute() }
        await refreshCompetitions()
    }

    /// Annulation par le créateur : manches ouvertes annulées, liens révoqués.
    func cancel(_ competition: Competition) async throws {
        try await call { try await api().rpc("cancel_competition", params: ["p_competition": competition.id]).execute() }
        await refreshCompetitions()
    }

    // MARK: - Invitations par lien

    struct CreateInvitationParams: Encodable { let p_competition: UUID; let p_expires_hours: Int; let p_max_uses: Int }

    func createInvitation(for competitionID: UUID, expiresHours: Int = 72, maxUses: Int = 10) async throws -> Invitation {
        try await call {
            try await api().rpc("create_invitation", params: CreateInvitationParams(
                p_competition: competitionID, p_expires_hours: expiresHours, p_max_uses: maxUses)).execute().value
        }
    }

    func invitations(for competitionID: UUID) async throws -> [Invitation] {
        try await call {
            try await api().from("invitations").select()
                .eq("competition_id", value: competitionID)
                .order("created_at", ascending: false)
                .execute().value
        }
    }

    func revokeInvitation(_ code: String) async throws {
        try await call { try await api().rpc("revoke_invitation", params: ["p_code": code]).execute() }
    }

    /// Aperçu public (fonctionne aussi sans être connecté : clé anon).
    func invitePreview(code: String) async throws -> InvitePreview {
        try await call { try await api().rpc("get_invite_preview", params: ["p_code": code]).execute().value }
    }

    /// Rejoint la compétition d'un lien ; retourne l'identifiant de la compétition.
    func redeemInvitation(code: String) async throws -> UUID {
        let id: UUID = try await call { try await api().rpc("redeem_invitation", params: ["p_code": code]).execute().value }
        async let a: Void = refreshCompetitions()
        async let b: Void = refreshFriends()
        _ = await (a, b)
        return id
    }

    // MARK: - Configuration distante & compte

    func refreshRemoteConfig() async {
        guard let client else { return }
        if let cfg: RemoteAppConfig = try? await client.from("app_config").select().single().execute().value {
            remoteConfig = cfg
        }
    }

    /// Suppression définitive du compte et de toutes ses données serveur (App Store 5.1.1(v)).
    func deleteAccount() async throws {
        try await call { try await api().rpc("delete_my_account").execute() }
        try? await client?.auth.signOut()
        userID = nil
        clear()
    }

    func roundEvents(_ roundID: UUID) async throws -> [RoundEvent] {
        try await call {
            try await api().from("round_events").select().eq("round_id", value: roundID)
                .order("at", ascending: true).execute().value
        }
    }

    func history(of competitionID: UUID) async throws -> [Round] {
        try await call {
            try await api().from("rounds")
                .select("*, round_results(*, profiles(username, avatar))")
                .eq("competition_id", value: competitionID)
                .order("alarm_at", ascending: false)
                .limit(30)
                .execute().value
        }
    }

    // MARK: - Manches en direct

    struct StartRoundParams: Encodable { let p_competition: UUID; let p_alarm_at: Date }

    func startRound(competitionID: UUID, alarmAt: Date) async throws -> UUID {
        try await call {
            try await api().rpc("start_round", params: StartRoundParams(p_competition: competitionID, p_alarm_at: alarmAt)).execute().value
        }
    }

    struct ProgressParams: Encodable { let p_round: UUID; let p_progress: Double; let p_mission: MissionConfig? }

    func reportProgress(roundID: UUID, progress: Double, mission: MissionConfig?) async {
        _ = try? await client?.rpc("report_progress", params: ProgressParams(p_round: roundID, p_progress: progress, p_mission: mission)).execute()
    }

    struct StartMissionParams: Encodable { let p_round: UUID; let p_mission: MissionConfig }

    /// Début de mission horodaté par le serveur (base du contrôle de durée minimale).
    func startMission(roundID: UUID, mission: MissionConfig) async throws {
        try await call { try await api().rpc("start_mission", params: StartMissionParams(p_round: roundID, p_mission: mission)).execute() }
    }

    func heartbeat(roundID: UUID) async {
        _ = try? await client?.rpc("heartbeat", params: ["p_round": roundID]).execute()
    }

    func abandon(roundID: UUID) async throws {
        try await call { try await api().rpc("abandon_round", params: ["p_round": roundID]).execute() }
    }

    struct CompleteParams: Encodable { let p_round: UUID; let p_proof: MissionProof }

    /// Valide la mission côté serveur ; retourne le rang attribué par le serveur.
    /// L'heure de fin, le rang et l'XP sont décidés par le serveur, pas par l'app.
    func completeMission(roundID: UUID, proof: MissionProof) async throws -> Int {
        let rank: Int = try await call {
            try await api().rpc("complete_mission_v2", params: CompleteParams(p_round: roundID, p_proof: proof)).execute().value
        }
        await refreshProfile()
        await refreshLeaderboard()
        return rank
    }

    func closeRound(_ roundID: UUID) async {
        _ = try? await client?.rpc("close_round", params: ["p_round": roundID]).execute()
    }

    func round(_ id: UUID) async throws -> Round {
        try await call {
            try await api().from("rounds").select("*, round_results(*, profiles(username, avatar))")
                .eq("id", value: id).single().execute().value
        }
    }

    /// Flux temps réel des changements d'une manche (Supabase Realtime).
    func roundChanges(_ roundID: UUID) -> AsyncStream<Void> {
        AsyncStream { continuation in
            guard let client else { continuation.finish(); return }
            let channel = client.channel("round-\(roundID.uuidString)")
            let changes = channel.postgresChange(AnyAction.self, schema: "public", table: "round_results",
                                                 filter: .eq("round_id", value: roundID.uuidString))
            let task = Task {
                do {
                    try await channel.subscribeWithError()
                } catch {
                    // Abonnement impossible (hors ligne…) : l'écran retombe sur le rafraîchissement
                    // périodique ; on termine le flux plutôt que d'attendre des événements fantômes.
                    continuation.finish()
                    return
                }
                for await _ in changes { continuation.yield(()) }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                task.cancel()
                Task { await client.removeChannel(channel) }
            }
        }
    }

    // MARK: - Classement

    func refreshLeaderboardIfNeeded() async { if leaderboard.isEmpty { await refreshLeaderboard() } }

    func refreshLeaderboard() async {
        guard let client, userID != nil else { return }
        leaderboard = (try? await client.rpc("friends_leaderboard").execute().value) ?? []
    }
}
