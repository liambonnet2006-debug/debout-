import Foundation
import DeboutCore

// DTO miroirs des tables Supabase (snake_case explicite).

struct Profile: Codable, Identifiable, Hashable {
    var id: UUID
    var username: String
    var friendCode: String
    var avatar: AvatarConfig?
    var room: RoomConfig?
    var xp: Int

    enum CodingKeys: String, CodingKey {
        case id, username, avatar, room, xp
        case friendCode = "friend_code"
    }

    /// Les colonnes jsonb valent `{}` par défaut : on tolère un objet vide.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        username = try c.decode(String.self, forKey: .username)
        friendCode = try c.decodeIfPresent(String.self, forKey: .friendCode) ?? ""
        avatar = try? c.decodeIfPresent(AvatarConfig.self, forKey: .avatar)
        room = try? c.decodeIfPresent(RoomConfig.self, forKey: .room)
        xp = try c.decodeIfPresent(Int.self, forKey: .xp) ?? 0
    }

    var displayAvatar: AvatarConfig { avatar ?? .seeded(id) }
}

/// Sous-ensemble de profil embarqué dans d'autres requêtes.
struct ProfileLite: Codable, Hashable {
    var username: String
    var avatar: AvatarConfig?

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        username = try c.decode(String.self, forKey: .username)
        avatar = try? c.decodeIfPresent(AvatarConfig.self, forKey: .avatar)
    }
}

struct Friendship: Codable, Identifiable, Hashable {
    enum Status: String, Codable { case pending, accepted, declined }
    var id: UUID
    var requesterID: UUID
    var addresseeID: UUID
    var status: Status
    var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, status
        case requesterID = "requester_id"
        case addresseeID = "addressee_id"
        case createdAt = "created_at"
    }

    func otherID(me: UUID) -> UUID { requesterID == me ? addresseeID : requesterID }
}

struct IncomingRequest: Identifiable, Hashable {
    let friendship: Friendship
    let profile: Profile?
    var id: UUID { friendship.id }
}

struct Competition: Codable, Identifiable, Hashable {
    var id: UUID
    var ownerID: UUID
    var title: String
    var mode: CompetitionMode
    var hour: Int
    var minute: Int
    var weekdays: [Int]
    var mission: MissionConfig
    var timezone: String
    var isActive: Bool
    /// `active` ou `cancelled` (v2). Absent sur un serveur v1 : actif.
    var status: String?
    var members: [CompetitionMember]?

    enum CodingKeys: String, CodingKey {
        case id, title, mode, hour, minute, weekdays, mission, timezone, status
        case ownerID = "owner_id"
        case isActive = "is_active"
        case members = "competition_members"
    }

    var isCancelled: Bool { status == "cancelled" || !isActive }
    var weekdaySet: Set<Weekday> { Set(weekdays.compactMap(Weekday.init(rawValue:))) }
    var timeZone: TimeZone { TimeZone(identifier: timezone) ?? .current }
    var acceptedCount: Int { members?.filter { $0.status == .accepted }.count ?? 0 }

    /// Heure affichée dans le fuseau de l'iPhone (ex. compétition à Paris vue depuis Montréal).
    var localTimeDescription: String {
        guard timeZone.identifier != TimeZone.current.identifier,
              let next = CompetitionClock(hour: hour, minute: minute, weekdays: weekdaySet, timeZone: timeZone)
                .upcoming(after: Date(), count: 1).first else { return timeString }
        return "\(timeString) (\(timeZone.identifier)) · \(next.formatted(date: .omitted, time: .shortened)) chez toi"
    }
    var timeString: String { String(format: "%02d:%02d", hour, minute) }
}

struct CompetitionMember: Codable, Hashable, Identifiable {
    enum Status: String, Codable { case invited, accepted, declined }
    var competitionID: UUID
    var userID: UUID
    var status: Status
    var assignedMission: MissionConfig?
    var profile: ProfileLite?

    var id: UUID { userID }

    enum CodingKeys: String, CodingKey {
        case status
        case competitionID = "competition_id"
        case userID = "user_id"
        case assignedMission = "assigned_mission"
        case profile = "profiles"
    }
}

/// Invitation reçue : ligne de membre + compétition embarquée.
struct CompetitionInvite: Codable, Identifiable, Hashable {
    var competitionID: UUID
    var status: CompetitionMember.Status
    var assignedMission: MissionConfig?
    var competition: Competition

    var id: UUID { competitionID }

    enum CodingKeys: String, CodingKey {
        case status
        case competitionID = "competition_id"
        case assignedMission = "assigned_mission"
        case competition = "competitions"
    }
}

struct Round: Codable, Identifiable, Hashable {
    var id: UUID
    var competitionID: UUID
    var roundDay: String
    var alarmAt: Date
    var winnerID: UUID?
    var closedAt: Date?
    /// `open`, `closed` ou `cancelled` (v2).
    var status: String?
    var results: [RoundResult]?

    var isCancelled: Bool { status == "cancelled" }
    var isOpen: Bool { status.map { $0 == "open" } ?? (closedAt == nil) }

    enum CodingKeys: String, CodingKey {
        case id, status
        case competitionID = "competition_id"
        case roundDay = "round_day"
        case alarmAt = "alarm_at"
        case winnerID = "winner_id"
        case closedAt = "closed_at"
        case results = "round_results"
    }
}

struct RoundResult: Codable, Hashable, Identifiable {
    var roundID: UUID
    var userID: UUID
    var status: ParticipantStatus
    var wokeAt: Date?
    var progress: Double
    var mission: MissionConfig?
    var completedAt: Date?
    var rank: Int?
    var xpAwarded: Int
    var missionStartedAt: Date?
    var lastSeenAt: Date?
    var profile: ProfileLite?

    var id: UUID { userID }

    func isDisconnected(now: Date = Date()) -> Bool {
        CompetitionRules.isDisconnected(lastSeen: lastSeenAt, status: status, now: now)
    }

    enum CodingKeys: String, CodingKey {
        case status, progress, mission, rank
        case missionStartedAt = "mission_started_at"
        case lastSeenAt = "last_seen_at"
        case roundID = "round_id"
        case userID = "user_id"
        case wokeAt = "woke_at"
        case completedAt = "completed_at"
        case xpAwarded = "xp_awarded"
        case profile = "profiles"
    }

    var asParticipant: ParticipantResult {
        ParticipantResult(userID: userID, username: profile?.username ?? "?", status: status, wokeAt: wokeAt,
                          progress: progress, completedAt: completedAt, rank: rank, mission: mission)
    }
}

struct LeaderboardRow: Codable, Hashable {
    var userID: UUID
    var username: String
    var avatar: AvatarConfig?
    var xp: Int
    var rounds: Int
    var wins: Int
    var completions: Int

    enum CodingKeys: String, CodingKey {
        case username, avatar, xp, rounds, wins, completions
        case userID = "user_id"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        userID = try c.decode(UUID.self, forKey: .userID)
        username = try c.decode(String.self, forKey: .username)
        avatar = try? c.decodeIfPresent(AvatarConfig.self, forKey: .avatar)
        xp = try c.decode(Int.self, forKey: .xp)
        rounds = try c.decode(Int.self, forKey: .rounds)
        wins = try c.decode(Int.self, forKey: .wins)
        completions = try c.decode(Int.self, forKey: .completions)
    }

    var entry: LeaderboardEntry {
        LeaderboardEntry(userID: userID, username: username, wins: wins, rounds: rounds, completions: completions, xp: xp)
    }
}

/// Lien d'invitation créé par un membre (table `invitations`).
struct Invitation: Codable, Identifiable, Hashable {
    var code: String
    var competitionID: UUID
    var createdAt: Date
    var expiresAt: Date
    var maxUses: Int
    var useCount: Int
    var revokedAt: Date?

    var id: String { code }

    enum CodingKeys: String, CodingKey {
        case code
        case competitionID = "competition_id"
        case createdAt = "created_at"
        case expiresAt = "expires_at"
        case maxUses = "max_uses"
        case useCount = "use_count"
        case revokedAt = "revoked_at"
    }

    var isUsable: Bool { revokedAt == nil && expiresAt > Date() && useCount < maxUses }

    var statusText: String {
        if revokedAt != nil { return "Révoqué" }
        if expiresAt <= Date() { return "Expiré" }
        if useCount >= maxUses { return "Complet" }
        return "\(useCount)/\(maxUses) utilisé(s) · expire \(expiresAt.formatted(.relative(presentation: .named)))"
    }

    func url(host: String) -> URL? { DeepLink.invite(code: code).universalURL(host: host) }
}

/// Aperçu public d'une invitation (`get_invite_preview`, accessible sans compte).
struct InvitePreview: Decodable, Hashable {
    struct Comp: Decodable, Hashable {
        var title: String
        var mode: CompetitionMode
        var hour: Int
        var minute: Int
        var weekdays: [Int]
        var timezone: String
        var mission: MissionConfig
        var players: Int
    }
    var valid: Bool
    var reason: String?
    var code: String?
    var inviter: String?
    var competition: Comp?
    var expiresAt: Date?

    enum CodingKeys: String, CodingKey {
        case valid, reason, code, inviter, competition
        case expiresAt = "expires_at"
    }

    var reasonText: String {
        switch reason {
        case "not_found": "Ce lien d'invitation n'existe pas. Vérifie qu'il a été copié en entier."
        case "revoked": "Ce lien a été désactivé par son créateur. Demande-lui un nouveau lien."
        case "expired": "Ce lien a expiré. Demande un nouveau lien à ton ami."
        case "exhausted": "Ce lien a déjà été utilisé le nombre de fois maximum."
        case "cancelled": "Ce défi a été annulé."
        default: "Cette invitation n'est plus valable."
        }
    }
}

/// Événement du journal d'une manche (`round_events`).
struct RoundEvent: Codable, Identifiable, Hashable {
    var id: Int
    var roundID: UUID
    var userID: UUID?
    var kind: String
    var at: Date

    enum CodingKeys: String, CodingKey {
        case id, kind, at
        case roundID = "round_id"
        case userID = "user_id"
    }

    var title: String {
        switch kind {
        case "joined": "s'est levé·e"
        case "mission_started": "a commencé sa mission"
        case "completed": "a validé sa mission"
        case "abandoned": "a abandonné"
        case "failed": "n'a pas terminé à temps"
        case "closed": "Fin de la manche"
        case "cancelled": "Manche annulée"
        case "rejected": "validation refusée (trop rapide)"
        default: kind
        }
    }
}

/// Erreurs serveur traduites (messages `raise exception` des fonctions SQL).
enum BackendError: LocalizedError {
    case notConfigured, notSignedIn, server(String), offline

    var errorDescription: String? {
        switch self {
        case .notConfigured: "Le serveur n'est pas configuré (voir README : Supabase)."
        case .notSignedIn: "Connecte-toi pour jouer avec tes amis."
        case .offline: "Pas de connexion Internet. Réessaie dès que tu as du réseau."
        case .server(let code): Self.translate(code)
        }
    }

    static func translate(_ code: String) -> String {
        switch code {
        case let c where c.contains("friend_code_not_found"): "Aucun joueur avec ce code."
        case let c where c.contains("cannot_add_self"): "C'est ton propre code 😄"
        case let c where c.contains("not_friends"): "Tu ne peux inviter que tes amis."
        case let c where c.contains("round_closed"): "Cette manche est terminée."
        case let c where c.contains("round_not_started"): "La manche n'a pas encore commencé."
        case let c where c.contains("round_too_old"): "Cette manche est trop ancienne."
        case let c where c.contains("not_member"): "Tu ne participes pas à cette compétition."
        case let c where c.contains("already_failed"): "Le temps est écoulé pour cette manche."
        case let c where c.contains("implausible_completion"): "Mission terminée trop vite pour être crédible : elle n'a pas été comptée."
        case let c where c.contains("round_cancelled"): "Cette manche a été annulée."
        case let c where c.contains("competition_inactive"): "Ce défi a été annulé ou n'existe plus."
        case let c where c.contains("not_owner"): "Seul le créateur du défi peut faire ça."
        case let c where c.contains("invite_not_found"): "Ce lien d'invitation n'existe pas."
        case let c where c.contains("invite_revoked"): "Ce lien a été désactivé par son créateur."
        case let c where c.contains("invite_expired"): "Ce lien a expiré. Demande un nouveau lien."
        case let c where c.contains("invite_exhausted"): "Ce lien a atteint son nombre maximal d'utilisations."
        case let c where c.contains("invite_already_used"): "Tu as déjà utilisé ce lien."
        case let c where c.contains("not_authenticated"): "Ta session a expiré : reconnecte-toi."
        case let c where c.contains("round_not_found"): "Manche introuvable."
        default: "Le serveur a refusé l'opération (\(code))."
        }
    }
}

/// Trace de validation envoyée au serveur (journal / litiges). Elle décrit comment la
/// mission a été validée ; elle ne prouve rien à elle seule : le serveur contrôle
/// surtout la durée entre `start_mission` et la complétion.
struct MissionProof: Codable, Hashable {
    var mission: MissionConfig
    var validator: String
    var count: Int
    var clientDuration: Double?
    var appVersion: String

    enum CodingKeys: String, CodingKey {
        case mission, validator, count
        case clientDuration = "client_duration"
        case appVersion = "app_version"
    }

    init(progress: MissionProgress) {
        mission = progress.mission
        validator = progress.validatedBy?.rawValue ?? "unknown"
        count = progress.current
        clientDuration = progress.duration
        appVersion = AppConfig.appVersion.description
    }
}
