import Foundation

/// Heure d'une compétition, exprimée dans le fuseau de la compétition
/// (ex. 07:00 Europe/Paris) : c'est le serveur qui fait foi.
public struct CompetitionClock: Hashable, Sendable {
    public var hour: Int
    public var minute: Int
    public var weekdays: Set<Weekday>
    public var timeZone: TimeZone

    public init(hour: Int, minute: Int, weekdays: Set<Weekday>, timeZone: TimeZone) {
        self.hour = hour; self.minute = minute; self.weekdays = weekdays; self.timeZone = timeZone
    }

    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        return c
    }

    /// Prochaines sonneries réelles (instants absolus), heure d'été comprise.
    public func upcoming(after date: Date, count: Int) -> [Date] {
        var out: [Date] = []
        var cursor = date
        while out.count < count,
              let next = AlarmSchedule.nextFireDate(hour: hour, minute: minute, weekdays: weekdays, after: cursor, calendar: calendar) {
            out.append(next)
            cursor = next
        }
        return out
    }

    /// Règle équivalente dans le fuseau de l'appareil, si elle existe : vrai quand
    /// les deux fuseaux ont le même décalage toute l'année ou presque (même pays).
    /// Nil si les prochaines sonneries ne tombent pas toutes à la même heure locale
    /// (changement d'heure décalé, voyage) : il faut alors programmer des dates fixes.
    public func deviceRule(in device: TimeZone, from date: Date, horizonDays: Int = 21) -> (hour: Int, minute: Int, weekdays: Set<Weekday>)? {
        var deviceCal = Calendar(identifier: .gregorian)
        deviceCal.timeZone = device
        let perWeek = max(1, weekdays.isEmpty ? 1 : weekdays.count)
        let dates = upcoming(after: date, count: weekdays.isEmpty ? 1 : perWeek * max(1, horizonDays / 7))
        guard let first = dates.first else { return nil }
        let f = deviceCal.dateComponents([.hour, .minute], from: first)
        var days = Set<Weekday>()
        for d in dates {
            let c = deviceCal.dateComponents([.hour, .minute, .weekday], from: d)
            guard c.hour == f.hour, c.minute == f.minute, let wd = c.weekday.flatMap(Weekday.init(rawValue:)) else { return nil }
            days.insert(wd)
        }
        return (f.hour ?? hour, f.minute ?? minute, weekdays.isEmpty ? [] : days)
    }
}

/// Ce qu'il faut programmer pour un réveil, sous une forme comparable.
public struct AlarmSpec: Hashable, Sendable {
    public enum Timing: Hashable, Sendable {
        /// Heure locale récurrente (survit aux changements d'heure, gérés par iOS).
        case recurring(hour: Int, minute: Int, weekdays: Set<Weekday>)
        /// Instants absolus (compétition dans un autre fuseau).
        case fixed([Date])
    }

    public var alarmID: UUID
    public var timing: Timing
    public var title: String
    public var sound: AlarmSound

    public init(alarmID: UUID, timing: Timing, title: String, sound: AlarmSound) {
        self.alarmID = alarmID; self.timing = timing; self.title = title; self.sound = sound
    }

    /// Empreinte stable, stockée après programmation pour éviter de tout reprogrammer
    /// à chaque lancement (et donc d'effacer une alarme qui serait en train de sonner).
    public var fingerprint: String {
        let t: String
        switch timing {
        case .recurring(let h, let m, let w):
            t = "r\(h):\(m):" + w.map(\.rawValue).sorted().map(String.init).joined(separator: ",")
        case .fixed(let dates):
            t = "f" + dates.map { String(Int($0.timeIntervalSince1970)) }.joined(separator: ",")
        }
        return "\(t)|\(sound.rawValue)|\(title)"
    }

    /// Spécification d'un réveil dans le fuseau de l'appareil. Un réveil lié à une
    /// compétition suit l'heure de la compétition (fuseau de la compétition).
    public static func make(for alarm: WakeAlarm, device: TimeZone, now: Date, fixedCount: Int = 6) -> AlarmSpec? {
        make(for: alarm, competition: alarm.competitionClock, device: device, now: now, fixedCount: fixedCount)
    }

    /// Identifiants système : l'identifiant du réveil pour une règle récurrente,
    /// un identifiant dérivé par date pour des dates fixes (une alarme système par date).
    public var systemIDs: [UUID] {
        switch timing {
        case .recurring: [alarmID]
        case .fixed(let dates): dates.indices.map { Self.derivedID(alarmID, index: $0) }
        }
    }

    public static func derivedID(_ id: UUID, index: Int) -> UUID {
        var u = id.uuid
        u.15 ^= UInt8(truncatingIfNeeded: index + 1)
        u.14 ^= 0xA5
        return UUID(uuid: u)
    }

    public static func make(for alarm: WakeAlarm, competition: CompetitionClock?, device: TimeZone,
                            now: Date, fixedCount: Int = 6) -> AlarmSpec? {
        guard alarm.isEnabled else { return nil }
        let title = alarm.label.isEmpty ? "Debout !" : alarm.label
        guard let comp = competition else {
            return AlarmSpec(alarmID: alarm.id, timing: .recurring(hour: alarm.hour, minute: alarm.minute, weekdays: alarm.weekdays),
                             title: title, sound: alarm.sound)
        }
        if let rule = comp.deviceRule(in: device, from: now) {
            return AlarmSpec(alarmID: alarm.id, timing: .recurring(hour: rule.hour, minute: rule.minute, weekdays: rule.weekdays),
                             title: title, sound: alarm.sound)
        }
        let dates = comp.upcoming(after: now, count: comp.weekdays.isEmpty ? 1 : fixedCount)
        guard !dates.isEmpty else { return nil }
        return AlarmSpec(alarmID: alarm.id, timing: .fixed(dates), title: title, sound: alarm.sound)
    }
}

/// Différence entre ce qui est programmé et ce qui devrait l'être.
public struct AlarmSyncPlan: Equatable, Sendable {
    public var toSchedule: [AlarmSpec]
    public var toCancel: [UUID]
    public var unchanged: [UUID]

    /// - Parameters:
    ///   - desired: réveils qui doivent être programmés ;
    ///   - scheduled: empreintes enregistrées lors de la dernière programmation ;
    ///   - presentInSystem: identifiants que le système déclare réellement programmés
    ///     (nil si inconnu). Un réveil absent du système est reprogrammé même si son
    ///     empreinte n'a pas changé (ex. une date fixe consommée, ou après une réinstallation).
    public static func make(desired: [AlarmSpec], scheduled: [UUID: String], presentInSystem: Set<UUID>?) -> AlarmSyncPlan {
        var plan = AlarmSyncPlan(toSchedule: [], toCancel: [], unchanged: [])
        let desiredIDs = Set(desired.map(\.alarmID))
        for spec in desired.sorted(by: { $0.alarmID.uuidString < $1.alarmID.uuidString }) {
            let present = presentInSystem?.contains(spec.alarmID) ?? true
            if scheduled[spec.alarmID] == spec.fingerprint && present {
                plan.unchanged.append(spec.alarmID)
            } else {
                if scheduled[spec.alarmID] != nil || presentInSystem?.contains(spec.alarmID) == true {
                    plan.toCancel.append(spec.alarmID)   // remplacer l'ancienne version
                }
                plan.toSchedule.append(spec)
            }
        }
        let stale = Set(scheduled.keys).union(presentInSystem ?? []).subtracting(desiredIDs)
        plan.toCancel.append(contentsOf: stale.sorted { $0.uuidString < $1.uuidString })
        return plan
    }
}
