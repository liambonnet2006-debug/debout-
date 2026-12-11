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
    var members: [CompetitionMember]?

    enum CodingKeys: String, CodingKey {
        case id, title, mode, hour, minute, weekdays, mission, timezone
        case ownerID = "owner_id"
        case isActive = "is_active"
        case members = "competition_members"
    }

    var weekdaySet: Set<Weekday> { Set(weekdays.compactMap(Weekday.init(rawValue:))) }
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
    var results: [RoundResult]?

    enum CodingKeys: String, CodingKey {
        case id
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
    var profile: ProfileLite?

    var id: UUID { userID }

    enum CodingKeys: String, CodingKey {
        case status, progress, mission, rank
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

/// Erreurs serveur traduites (messages `raise exception` des fonctions SQL).
enum BackendError: LocalizedError {
    case notConfigured, notSignedIn, server(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: "Le serveur n'est pas configuré (voir README : Supabase)."
        case .notSignedIn: "Connecte-toi pour jouer avec tes amis."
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
        default: code
        }
    }
}
