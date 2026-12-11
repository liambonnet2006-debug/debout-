import Foundation

/// Calcule les prochaines occurrences d'un réveil.
public enum AlarmSchedule {

    /// Prochaine date de sonnerie strictement après `date`.
    /// Sans jours de répétition : prochaine occurrence de l'heure (aujourd'hui ou demain).
    public static func nextFireDate(hour: Int, minute: Int, weekdays: Set<Weekday>,
                                    after date: Date, calendar: Calendar = .current) -> Date? {
        var components = DateComponents()
        components.hour = hour
        components.minute = minute
        components.second = 0

        if weekdays.isEmpty {
            return calendar.nextDate(after: date, matching: components, matchingPolicy: .nextTime)
        }
        return weekdays.compactMap { day -> Date? in
            var c = components
            c.weekday = day.rawValue
            return calendar.nextDate(after: date, matching: c, matchingPolicy: .nextTime)
        }.min()
    }

    public static func nextFireDate(for alarm: WakeAlarm, after date: Date, calendar: Calendar = .current) -> Date? {
        guard alarm.isEnabled else { return nil }
        return nextFireDate(hour: alarm.hour, minute: alarm.minute, weekdays: alarm.weekdays, after: date,
                            calendar: alarm.calendar(default: calendar))
    }

    /// Dernière sonnerie d'un réveil (dans son propre fuseau s'il est lié à une compétition).
    public static func lastFireDate(for alarm: WakeAlarm, onOrBefore date: Date, lookback: TimeInterval,
                                    calendar: Calendar = .current) -> Date? {
        lastFireDate(hour: alarm.hour, minute: alarm.minute, weekdays: alarm.weekdays, onOrBefore: date,
                     lookback: lookback, calendar: alarm.calendar(default: calendar))
    }

    /// Dernière sonnerie théorique au plus tard à `date` (incluse), dans la fenêtre `lookback`.
    /// Sert à détecter, à l'ouverture de l'app, qu'un réveil vient de sonner.
    public static func lastFireDate(hour: Int, minute: Int, weekdays: Set<Weekday>, onOrBefore date: Date,
                                    lookback: TimeInterval, calendar: Calendar = .current) -> Date? {
        let start = date.addingTimeInterval(-lookback)
        guard let candidate = nextFireDate(hour: hour, minute: minute, weekdays: weekdays,
                                           after: start.addingTimeInterval(-1), calendar: calendar) else { return nil }
        return candidate <= date ? candidate : nil
    }

    /// Durée lisible jusqu'à la prochaine sonnerie (« dans 7 h 12 min »).
    public static func countdownText(from now: Date, to fire: Date) -> String {
        let total = max(0, Int(fire.timeIntervalSince(now)))
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60
        if days > 0 { return "dans \(days) j \(hours) h" }
        if hours > 0 { return "dans \(hours) h \(minutes) min" }
        if minutes > 0 { return "dans \(minutes) min" }
        return "dans moins d'une minute"
    }

    /// Jour « calendaire » d'une manche (clé d'unicité côté serveur), au format yyyy-MM-dd.
    public static func roundDay(for fireDate: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: fireDate)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}
