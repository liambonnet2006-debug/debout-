import Foundation

/// Résultat d'un réveil (solo ou compétition), base de toutes les statistiques.
public struct WakeRecord: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    /// Réveil local à l'origine de ce résultat.
    public var alarmID: UUID?
    /// Manche serveur (compétition) le cas échéant.
    public var roundID: UUID?
    public var alarmAt: Date
    public var wokeAt: Date?
    public var completedAt: Date?
    public var mission: MissionConfig
    /// Rang dans la compétition (1 = vainqueur) ; nil en solo.
    public var rank: Int?
    public var participants: Int
    public var competitionTitle: String?

    public init(id: UUID = UUID(), alarmID: UUID? = nil, roundID: UUID? = nil, alarmAt: Date, wokeAt: Date? = nil, completedAt: Date? = nil,
                mission: MissionConfig, rank: Int? = nil, participants: Int = 1, competitionTitle: String? = nil) {
        self.id = id
        self.alarmID = alarmID
        self.roundID = roundID
        self.alarmAt = alarmAt
        self.wokeAt = wokeAt
        self.completedAt = completedAt
        self.mission = mission
        self.rank = rank
        self.participants = participants
        self.competitionTitle = competitionTitle
    }

    public var isSuccess: Bool { completedAt != nil }
    public var isCompetition: Bool { participants > 1 }
    public var isWin: Bool { isCompetition && rank == 1 }
    public var isLoss: Bool { isCompetition && !isWin }

    /// Temps entre la sonnerie et la fin de mission.
    public var timeToComplete: TimeInterval? { completedAt.map { $0.timeIntervalSince(alarmAt) } }
}

public enum XPRules {
    public static let missionCompleted = 20
    public static let competitionWin = 50
    public static let fastBonus = 15          // mission finie en moins de 5 min
    public static let streakBonusPerDay = 2   // plafonné
    public static let maxStreakBonus = 20

    public static func xp(for record: WakeRecord, streakBefore: Int) -> Int {
        guard record.isSuccess else { return 0 }
        var xp = missionCompleted
        if record.isWin { xp += competitionWin }
        if let t = record.timeToComplete, t <= 300 { xp += fastBonus }
        xp += min(maxStreakBonus, streakBefore * streakBonusPerDay)
        return xp
    }
}

public struct Level: Hashable, Sendable {
    public let number: Int
    public let xpIntoLevel: Int
    public let xpForNextLevel: Int

    public var fraction: Double { Double(xpIntoLevel) / Double(max(1, xpForNextLevel)) }

    /// XP cumulée nécessaire pour atteindre le niveau `n` (niveau 1 = 0 XP).
    /// Courbe : 100, 250, 450, 700… (+50 par niveau).
    public static func totalXP(toReach n: Int) -> Int {
        guard n > 1 else { return 0 }
        let k = n - 1
        return 100 * k + 25 * k * (k - 1)
    }

    public static func from(xp: Int) -> Level {
        let xp = max(0, xp)
        var n = 1
        while totalXP(toReach: n + 1) <= xp { n += 1 }
        let base = totalXP(toReach: n)
        return Level(number: n, xpIntoLevel: xp - base, xpForNextLevel: totalXP(toReach: n + 1) - base)
    }

    public var title: String {
        switch number {
        case ..<3: "Marmotte"
        case 3..<6: "Lève-tôt"
        case 6..<10: "Coq du matin"
        case 10..<15: "Sprinteur de l'aube"
        default: "Légende du réveil"
        }
    }
}

public struct WakeStats: Hashable, Sendable {
    public var total = 0
    public var successes = 0
    public var wins = 0
    public var losses = 0
    public var currentStreak = 0
    public var bestStreak = 0
    public var averageTimeToComplete: TimeInterval?
    public var xp = 0

    public var successRate: Double { total == 0 ? 0 : Double(successes) / Double(total) }
    public var winRate: Double { wins + losses == 0 ? 0 : Double(wins) / Double(wins + losses) }
    public var level: Level { Level.from(xp: xp) }

    /// Calcule les statistiques. Une série = jours calendaires consécutifs
    /// avec au moins un réveil réussi et aucun réveil manqué ce jour-là.
    public static func compute(from records: [WakeRecord], now: Date = Date(), calendar: Calendar = .current) -> WakeStats {
        var stats = WakeStats()
        let sorted = records.sorted { $0.alarmAt < $1.alarmAt }
        stats.total = sorted.count
        stats.successes = sorted.filter(\.isSuccess).count
        stats.wins = sorted.filter(\.isWin).count
        stats.losses = sorted.filter(\.isLoss).count

        let times = sorted.compactMap(\.timeToComplete)
        if !times.isEmpty { stats.averageTimeToComplete = times.reduce(0, +) / Double(times.count) }

        // Agrégation par jour : un jour est réussi si tous ses réveils le sont.
        var dayOK: [Date: Bool] = [:]
        for r in sorted {
            let day = calendar.startOfDay(for: r.alarmAt)
            dayOK[day] = (dayOK[day] ?? true) && r.isSuccess
        }

        var running = 0
        var previousDay: Date?
        for day in dayOK.keys.sorted() {
            let ok = dayOK[day]!
            if ok {
                if let prev = previousDay, let expected = calendar.date(byAdding: .day, value: 1, to: prev), calendar.isDate(day, inSameDayAs: expected) {
                    running += 1
                } else {
                    running = 1
                }
                stats.bestStreak = max(stats.bestStreak, running)
            } else {
                running = 0
            }
            previousDay = day
        }
        // La série courante n'est vivante que si le dernier jour réussi est aujourd'hui ou hier.
        if let last = previousDay, running > 0 {
            let today = calendar.startOfDay(for: now)
            let gap = calendar.dateComponents([.day], from: last, to: today).day ?? 0
            stats.currentStreak = gap <= 1 ? running : 0
        }

        // XP rejouée dans l'ordre chronologique.
        var streak = 0
        var lastSuccessDay: Date?
        for r in sorted {
            let day = calendar.startOfDay(for: r.alarmAt)
            stats.xp += XPRules.xp(for: r, streakBefore: streak)
            if r.isSuccess {
                if lastSuccessDay != day {
                    if let l = lastSuccessDay, let next = calendar.date(byAdding: .day, value: 1, to: l), calendar.isDate(day, inSameDayAs: next) {
                        streak += 1
                    } else {
                        streak = 1
                    }
                    lastSuccessDay = day
                }
            } else {
                streak = 0
                lastSuccessDay = nil
            }
        }
        return stats
    }
}
