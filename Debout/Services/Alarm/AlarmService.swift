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
@MainActor
@Observable
final class AlarmService {
    private(set) var reliability: AlarmReliability = .none
    /// Identifiant du réveil en train de sonner (détecté via `alarmUpdates`).
    private(set) var alertingAlarmID: UUID?

    @ObservationIgnored private let manager = AlarmManager.shared
    @ObservationIgnored private var observeTask: Task<Void, Never>?

    init() {
        refreshReliability()
        observeTask = Task { [weak self] in
            guard let updates = self?.manager.alarmUpdates else { return }
            for await alarms in updates {
                let alerting = alarms.first { $0.state == .alerting }
                await MainActor.run { self?.alertingAlarmID = alerting?.id }
            }
        }
    }

    // MARK: Autorisations

    func refreshReliability() {
        Task {
            let notif = await UNUserNotificationCenter.current().notificationSettings()
            let notifOK = notif.authorizationStatus == .authorized
            reliability = manager.authorizationState == .authorized ? .systemAlarm : (notifOK ? .notificationsOnly : .none)
        }
    }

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

    /// Resynchronise tous les réveils : annule ce qui existe puis reprogramme les réveils actifs.
    func sync(_ alarms: [WakeAlarm]) async {
        // AlarmKit
        if let existing = try? manager.alarms {
            for a in existing { try? manager.cancel(id: a.id) }
        }
        // Notifications de repli
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()

        for alarm in alarms where alarm.isEnabled {
            if manager.authorizationState == .authorized {
                await scheduleWithAlarmKit(alarm)
            } else {
                await scheduleNotifications(alarm)
            }
        }
        refreshReliability()
    }

    /// Arrête la sonnerie d'un réveil en cours (après validation de la mission).
    func stopRinging(_ id: UUID) {
        try? manager.stop(id: id)
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    }

    private func scheduleWithAlarmKit(_ alarm: WakeAlarm) async {
        let alert = AlarmPresentation.Alert(
            title: LocalizedStringResource(stringLiteral: alarm.label.isEmpty ? "Debout !" : alarm.label),
            stopButton: AlarmButton(text: "Arrêter", textColor: .white, systemImageName: "stop.circle"),
            secondaryButton: AlarmButton(text: "Mission", textColor: .white, systemImageName: alarm.mission.kind.symbol),
            secondaryButtonBehavior: .custom
        )
        let attributes = AlarmAttributes<DeboutAlarmMetadata>(
            presentation: AlarmPresentation(alert: alert),
            metadata: DeboutAlarmMetadata(alarmID: alarm.id.uuidString, competition: alarm.competitionID != nil),
            tintColor: Theme.sunrise
        )

        let time = Alarm.Schedule.Relative.Time(hour: alarm.hour, minute: alarm.minute)
        let recurrence: Alarm.Schedule.Relative.Recurrence =
            alarm.weekdays.isEmpty ? .never : .weekly(alarm.weekdays.map(\.localeWeekday))
        let schedule = Alarm.Schedule.relative(.init(time: time, repeats: recurrence))

        let sound: AlertConfiguration.AlertSound = alarm.sound.fileName.map { .named($0) } ?? .default

        let configuration = AlarmManager.AlarmConfiguration<DeboutAlarmMetadata>(
            countdownDuration: nil,
            schedule: schedule,
            attributes: attributes,
            stopIntent: nil,
            secondaryIntent: OpenMissionIntent(alarmID: alarm.id.uuidString),
            sound: sound
        )
        do {
            _ = try await manager.schedule(id: alarm.id, configuration: configuration)
        } catch {
            print("AlarmKit schedule error: \(error)")
            await scheduleNotifications(alarm)
        }
    }

    /// Repli : une salve de 4 notifications espacées de 30 s par occurrence
    /// (limite iOS : 64 notifications en attente au total).
    private func scheduleNotifications(_ alarm: WakeAlarm) async {
        let center = UNUserNotificationCenter.current()
        let days: [Weekday?] = alarm.weekdays.isEmpty ? [nil] : Array(alarm.weekdays)
        for day in days {
            for burst in 0..<4 {
                let content = UNMutableNotificationContent()
                content.title = alarm.label.isEmpty ? "Debout !" : alarm.label
                content.body = "Mission : \(alarm.mission.summary). Ouvre Debout pour la valider."
                content.sound = alarm.sound.fileName.map { UNNotificationSound(named: UNNotificationSoundName($0)) } ?? .default
                content.interruptionLevel = .timeSensitive
                content.userInfo = ["alarmID": alarm.id.uuidString]

                // Rafale : +0 s, +30 s, +60 s, +90 s.
                let total = alarm.hour * 60 + alarm.minute + burst / 2
                var comps = DateComponents()
                comps.hour = (total / 60) % 24
                comps.minute = total % 60
                comps.second = (burst % 2) * 30
                if let day { comps.weekday = day.rawValue }
                let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: day != nil)
                let id = "\(alarm.id.uuidString)-\(day?.rawValue ?? 0)-\(burst)"
                try? await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
            }
        }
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
