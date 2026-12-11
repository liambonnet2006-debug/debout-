import Foundation
import SwiftUI
import AlarmKit
import ActivityKit
import AppIntents
import UserNotifications
import DeboutCore

/// Métadonnées attachées à chaque alarme AlarmKit.
struct DeboutAlarmMetadata: AlarmMetadata {
    var alarmID: String
    var competition: Bool
}

/// Niveau de fiabilité réel du réveil, affiché à l'utilisateur.
enum AlarmReliability: Equatable {
    /// AlarmKit autorisé : vraie alarme système (sonne en silencieux / Concentration, app fermée).
    case systemAlarm
    /// Repli : notifications locales. Ne sonne PAS en mode silencieux, son limité à 30 s.
    case notificationsOnly
    /// Rien d'autorisé.
    case none

    var title: String {
        switch self {
        case .systemAlarm: "Réveil système fiable"
        case .notificationsOnly: "Mode dégradé (notifications)"
        case .none: "Réveils non autorisés"
        }
    }

    var explanation: String {
        switch self {
        case .systemAlarm:
            "Debout utilise AlarmKit : tes réveils sonnent comme ceux de l'app Horloge, même app fermée, en mode silencieux ou en Concentration."
        case .notificationsOnly:
            "AlarmKit est refusé : Debout envoie des notifications. Elles ne sonnent pas si l'iPhone est en silencieux ou en Concentration, et leur son est limité à 30 secondes. Autorise les alarmes dans Réglages pour un vrai réveil."
        case .none:
            "Ni les alarmes ni les notifications ne sont autorisées. Aucun réveil ne peut sonner."
        }
    }
}

/// Programme les réveils auprès du système.
///
/// La synchronisation est différentielle (`AlarmSyncPlan`) : seuls les réveils modifiés
/// sont annulés puis reprogrammés. Une alarme en train de sonner n'est jamais annulée
/// par une resynchronisation (ex. ouverture de l'app pendant la sonnerie).
@MainActor
@Observable
final class AlarmService {
    private(set) var reliability: AlarmReliability = .none
    /// Identifiant du réveil (WakeAlarm) en train de sonner, détecté via `alarmUpdates`.
    private(set) var alertingAlarmID: UUID?
    private(set) var lastSyncError: String?

    @ObservationIgnored private let manager = AlarmManager.shared
    @ObservationIgnored private var tasks: [Task<Void, Never>] = []
    @ObservationIgnored private let defaults = AppConfig.sharedDefaults
    /// Appelé quand le système change d'état (autorisation, fuseau horaire) : l'app resynchronise.
    @ObservationIgnored var onNeedsResync: (() -> Void)?

    private static let fingerprintsKey = "alarm.fingerprints.v2"
    private static let ownersKey = "alarm.owners.v2"

    /// Empreinte de la dernière programmation, par réveil.
    private var fingerprints: [UUID: String] {
        get { decode(Self.fingerprintsKey) ?? [:] }
        set { encode(newValue, Self.fingerprintsKey) }
    }

    /// Identifiant système → réveil (pour les dates fixes, qui utilisent des identifiants dérivés).
    private var owners: [UUID: UUID] {
        get { decode(Self.ownersKey) ?? [:] }
        set { encode(newValue, Self.ownersKey) }
    }

    init() {
        refreshReliability()
        tasks.append(Task { [weak self] in
            guard let updates = self?.manager.alarmUpdates else { return }
            for await alarms in updates {
                guard let self else { return }
                let alerting = alarms.first { $0.state == .alerting }
                self.alertingAlarmID = alerting.map { self.owners[$0.id] ?? $0.id }
            }
        })
        tasks.append(Task { [weak self] in
            guard let updates = self?.manager.authorizationUpdates else { return }
            for await _ in updates {
                guard let self else { return }
                self.refreshReliability()
                self.onNeedsResync?()
            }
        })
        // Voyage, changement manuel de fuseau : les réveils de compétition suivent
        // le fuseau de la compétition et doivent être recalculés.
        tasks.append(Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NSSystemTimeZoneDidChange) {
                self?.onNeedsResync?()
            }
        })
        tasks.append(Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NSSystemClockDidChange) {
                self?.onNeedsResync?()
            }
        })
    }

    // MARK: Autorisations

    func refreshReliability() {
        Task {
            let notif = await UNUserNotificationCenter.current().notificationSettings()
            let notifOK = notif.authorizationStatus == .authorized
            reliability = manager.authorizationState == .authorized ? .systemAlarm : (notifOK ? .notificationsOnly : .none)
        }
    }

    var isAlarmKitDenied: Bool { manager.authorizationState == .denied }

    /// Demande AlarmKit, et en repli les notifications.
    func requestAuthorization() async {
        var alarmOK = manager.authorizationState == .authorized
        if manager.authorizationState == .notDetermined {
            alarmOK = (try? await manager.requestAuthorization()) == .authorized
        }
        if !alarmOK {
            _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        }
        refreshReliability()
    }

    // MARK: Programmation

    func sync(_ alarms: [WakeAlarm], now: Date = Date()) async {
        let specs = alarms.compactMap { AlarmSpec.make(for: $0, device: .current, now: now) }
        let byID = Dictionary(uniqueKeysWithValues: alarms.map { ($0.id, $0) })
        lastSyncError = nil

        guard manager.authorizationState == .authorized else {
            // AlarmKit indisponible : on retire d'éventuelles alarmes système et on passe aux notifications.
            cancelAllSystemAlarms()
            await scheduleNotifications(specs, alarms: byID)
            refreshReliability()
            return
        }
        // AlarmKit autorisé : les notifications de repli ne servent plus.
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()

        let system = (try? manager.alarms) ?? []
        let alerting = Set(system.filter { $0.state == .alerting }.map(\.id))
        let ownerMap = owners
        let present = Set(system.map { ownerMap[$0.id] ?? $0.id })
        let plan = AlarmSyncPlan.make(desired: specs, scheduled: fingerprints, presentInSystem: present)

        var prints = fingerprints
        var newOwners = ownerMap
        for id in plan.toCancel {
            for sys in system where (ownerMap[sys.id] ?? sys.id) == id && !alerting.contains(sys.id) {
                try? manager.cancel(id: sys.id)
                newOwners[sys.id] = nil
            }
            prints[id] = nil
        }
        for spec in plan.toSchedule {
            guard let alarm = byID[spec.alarmID] else { continue }
            do {
                try await schedule(spec, alarm: alarm, skipping: alerting)
                prints[spec.alarmID] = spec.fingerprint
                for sid in spec.systemIDs { newOwners[sid] = spec.alarmID }
            } catch {
                lastSyncError = "Le réveil « \(spec.title) » n'a pas pu être programmé : \(error.localizedDescription)"
            }
        }
        fingerprints = prints
        owners = newOwners
        refreshReliability()
    }

    /// Arrête la sonnerie d'un réveil en cours (après validation de la mission).
    func stopRinging(_ id: UUID) {
        let ownerMap = owners
        for sys in (try? manager.alarms) ?? [] where (ownerMap[sys.id] ?? sys.id) == id && sys.state == .alerting {
            try? manager.stop(id: sys.id)
        }
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        // Une date fixe consommée doit être remplacée par la suivante.
        onNeedsResync?()
    }

    private func cancelAllSystemAlarms() {
        for a in (try? manager.alarms) ?? [] where a.state != .alerting { try? manager.cancel(id: a.id) }
        fingerprints = [:]
        owners = [:]
    }

    private func schedule(_ spec: AlarmSpec, alarm: WakeAlarm, skipping alerting: Set<UUID>) async throws {
        let alert = AlarmPresentation.Alert(
            title: LocalizedStringResource(stringLiteral: spec.title),
            stopButton: AlarmButton(text: "Arrêter", textColor: .white, systemImageName: "stop.circle"),
            secondaryButton: AlarmButton(text: "Mission", textColor: .white, systemImageName: alarm.mission.kind.symbol),
            secondaryButtonBehavior: .custom
        )
        let attributes = AlarmAttributes<DeboutAlarmMetadata>(
            presentation: AlarmPresentation(alert: alert),
            metadata: DeboutAlarmMetadata(alarmID: alarm.id.uuidString, competition: alarm.competitionID != nil),
            tintColor: Theme.sunrise
        )
        let sound: AlertConfiguration.AlertSound = spec.sound.fileName.map { .named($0) } ?? .default

        func configuration(_ schedule: Alarm.Schedule) -> AlarmManager.AlarmConfiguration<DeboutAlarmMetadata> {
            AlarmManager.AlarmConfiguration<DeboutAlarmMetadata>(
                countdownDuration: nil,
                schedule: schedule,
                attributes: attributes,
                stopIntent: nil,
                secondaryIntent: OpenMissionIntent(alarmID: alarm.id.uuidString),
                sound: sound
            )
        }

        switch spec.timing {
        case .recurring(let hour, let minute, let weekdays):
            guard !alerting.contains(spec.alarmID) else { return }
            let time = Alarm.Schedule.Relative.Time(hour: hour, minute: minute)
            let recurrence: Alarm.Schedule.Relative.Recurrence =
                weekdays.isEmpty ? .never : .weekly(weekdays.sorted().map(\.localeWeekday))
            _ = try await manager.schedule(id: spec.alarmID, configuration: configuration(.relative(.init(time: time, repeats: recurrence))))
        case .fixed(let dates):
            for (sid, date) in zip(spec.systemIDs, dates) where !alerting.contains(sid) {
                _ = try await manager.schedule(id: sid, configuration: configuration(.fixed(date)))
            }
        }
    }

    /// Repli : salves de notifications (4 à 30 s d'écart par occurrence).
    /// iOS limite à 64 notifications en attente : on s'arrête avant.
    private func scheduleNotifications(_ specs: [AlarmSpec], alarms: [UUID: WakeAlarm]) async {
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        fingerprints = [:]
        var budget = 64
        for spec in specs {
            guard let alarm = alarms[spec.alarmID] else { continue }
            var triggers: [(String, UNNotificationTrigger)] = []
            switch spec.timing {
            case .recurring(let hour, let minute, let weekdays):
                let days: [Weekday?] = weekdays.isEmpty ? [nil] : weekdays.sorted()
                for day in days {
                    for burst in 0..<4 {
                        let total = hour * 60 + minute + burst / 2
                        var comps = DateComponents()
                        comps.hour = (total / 60) % 24
                        comps.minute = total % 60
                        comps.second = (burst % 2) * 30
                        if let day { comps.weekday = day.rawValue }
                        triggers.append(("\(alarm.id.uuidString)-\(day?.rawValue ?? 0)-\(burst)",
                                         UNCalendarNotificationTrigger(dateMatching: comps, repeats: day != nil)))
                    }
                }
            case .fixed(let dates):
                for (i, date) in dates.enumerated() {
                    for burst in 0..<4 {
                        let fire = date.addingTimeInterval(Double(burst) * 30)
                        let interval = fire.timeIntervalSinceNow
                        guard interval > 1 else { continue }
                        triggers.append(("\(alarm.id.uuidString)-f\(i)-\(burst)",
                                         UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)))
                    }
                }
            }
            for (id, trigger) in triggers {
                guard budget > 0 else { break }
                let content = UNMutableNotificationContent()
                content.title = spec.title
                content.body = "Mission : \(alarm.mission.summary). Ouvre Debout pour la valider."
                content.sound = spec.sound.fileName.map { UNNotificationSound(named: UNNotificationSoundName($0)) } ?? .default
                content.interruptionLevel = .timeSensitive
                content.userInfo = ["alarmID": alarm.id.uuidString]
                try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
                budget -= 1
            }
        }
    }

    // MARK: Persistance des empreintes

    private func decode<T: Decodable>(_ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private func encode<T: Encodable>(_ value: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(value), forKey: key)
    }
}

extension Weekday {
    var localeWeekday: Locale.Weekday {
        switch self {
        case .sunday: .sunday
        case .monday: .monday
        case .tuesday: .tuesday
        case .wednesday: .wednesday
        case .thursday: .thursday
        case .friday: .friday
        case .saturday: .saturday
        }
    }
}
