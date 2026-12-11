import Foundation

/// Résultat d'un participant dans une manche (miroir de la table `round_results`).
public struct ParticipantResult: Codable, Identifiable, Hashable, Sendable {
    public var userID: UUID
    public var username: String
    public var status: ParticipantStatus
    public var wokeAt: Date?
    public var progress: Double
    public var completedAt: Date?
    public var rank: Int?
    public var mission: MissionConfig?

    public var id: UUID { userID }

    public init(userID: UUID, username: String, status: ParticipantStatus = .sleeping, wokeAt: Date? = nil,
                progress: Double = 0, completedAt: Date? = nil, rank: Int? = nil, mission: MissionConfig? = nil) {
        self.userID = userID
        self.username = username
        self.status = status
        self.wokeAt = wokeAt
        self.progress = progress
        self.completedAt = completedAt
        self.rank = rank
        self.mission = mission
    }
}

public enum CompetitionRules {

    /// Mission effective d'un participant selon le mode.
    /// - firstWins : la mission de son propre réveil (à défaut celle de la compétition) ;
    /// - sameMission : la mission de la compétition, imposée ;
    /// - custom : la mission assignée au joueur (à défaut celle de la compétition).
    public static func resolveMission(mode: CompetitionMode, competitionMission: MissionConfig,
                                      assignedMission: MissionConfig?, personalMission: MissionConfig?) -> MissionConfig {
        switch mode {
        case .firstWins: personalMission ?? competitionMission
        case .sameMission: competitionMission
        case .custom: assignedMission ?? competitionMission
        }
    }

    /// Classement affiché en direct :
    /// 1. ceux qui ont terminé, par heure de fin ;
    /// 2. ceux en cours, par progression décroissante puis heure de réveil ;
    /// 3. les réveillés sans progression ; 4. ceux qui dorment ; 5. les échecs.
    public static func liveRanking(_ results: [ParticipantResult]) -> [ParticipantResult] {
        func bucket(_ r: ParticipantResult) -> Int {
            switch r.status {
            case .completed: 0
            case .inProgress: 1
            case .awake: 2
            case .sleeping: 3
            case .failed, .abandoned: 4
            }
        }
        return results.sorted { a, b in
            let ba = bucket(a), bb = bucket(b)
            if ba != bb { return ba < bb }
            switch a.status {
            case .completed:
                return (a.completedAt ?? .distantFuture) < (b.completedAt ?? .distantFuture)
            case .inProgress, .awake:
                if a.progress != b.progress { return a.progress > b.progress }
                return (a.wokeAt ?? .distantFuture) < (b.wokeAt ?? .distantFuture)
            default:
                return a.username.localizedCaseInsensitiveCompare(b.username) == .orderedAscending
            }
        }
    }

    /// Rangs « sportifs » des participants qui ont terminé : deux heures de fin
    /// identiques donnent le même rang (1, 1, 3). Miroir de `rank_at` côté serveur.
    public static func ranks(_ results: [ParticipantResult]) -> [UUID: Int] {
        let done = results.filter { $0.status == .completed }.compactMap { r in r.completedAt.map { (r.userID, $0) } }
        var out: [UUID: Int] = [:]
        for (id, t) in done { out[id] = 1 + done.filter { $0.1 < t }.count }
        return out
    }

    /// Un joueur dont l'app n'a pas donné signe de vie depuis `timeout` est affiché « hors ligne ».
    /// Ce n'est qu'un affichage : son résultat reste ouvert jusqu'à la fin de la manche.
    public static func isDisconnected(lastSeen: Date?, status: ParticipantStatus, now: Date, timeout: TimeInterval = 90) -> Bool {
        guard !status.isFinal, status != .sleeping, let lastSeen else { return false }
        return now.timeIntervalSince(lastSeen) > timeout
    }

    public static func winner(of results: [ParticipantResult]) -> ParticipantResult? {
        results.filter { $0.status == .completed }.min { ($0.completedAt ?? .distantFuture) < ($1.completedAt ?? .distantFuture) }
    }

    /// Une manche est terminée quand tout le monde a un statut final
    /// ou quand la fenêtre de jeu (par défaut 2 h) est écoulée.
    public static func isRoundOver(_ results: [ParticipantResult], alarmAt: Date, now: Date, window: TimeInterval = 7_200) -> Bool {
        results.allSatisfy { $0.status.isFinal } || now.timeIntervalSince(alarmAt) >= window
    }
}

/// Ligne du classement entre amis.
public struct LeaderboardEntry: Codable, Identifiable, Hashable, Sendable {
    public var userID: UUID
    public var username: String
    public var wins: Int
    public var rounds: Int
    public var completions: Int
    public var xp: Int

    public var id: UUID { userID }
    public var winRate: Double { rounds == 0 ? 0 : Double(wins) / Double(rounds) }

    public init(userID: UUID, username: String, wins: Int, rounds: Int, completions: Int, xp: Int) {
        self.userID = userID
        self.username = username
        self.wins = wins
        self.rounds = rounds
        self.completions = completions
        self.xp = xp
    }

    /// Tri : victoires, puis taux de victoire, puis XP, puis nom.
    public static func ranked(_ entries: [LeaderboardEntry]) -> [LeaderboardEntry] {
        entries.sorted {
            if $0.wins != $1.wins { return $0.wins > $1.wins }
            if $0.winRate != $1.winRate { return $0.winRate > $1.winRate }
            if $0.xp != $1.xp { return $0.xp > $1.xp }
            return $0.username.localizedCaseInsensitiveCompare($1.username) == .orderedAscending
        }
    }
}
