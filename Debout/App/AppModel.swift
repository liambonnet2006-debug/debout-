import Foundation
import SwiftUI
import UserNotifications
import DeboutCore

/// Une session de réveil en cours : de la sonnerie jusqu'à l'écran de résultat.
@MainActor
@Observable
final class WakeSession: Identifiable {
    enum Phase { case live, mission, result }

    struct Result {
        var success: Bool
        var rank: Int?
        var participants: Int
        var duration: TimeInterval?
        var xpGained: Int
        var newLevel: Int?
        var unlocked: [String]
        var winnerName: String?
    }

    let id = UUID()
    let alarm: WakeAlarm?
    let fireDate: Date
    var mission: MissionConfig
    let competitionID: UUID?
    var competitionTitle: String?
    var roundID: UUID?
    var phase: Phase
    var result: Result?
    var warning: String?
    let isPractice: Bool
    var recordID = UUID()

    init(alarm: WakeAlarm?, fireDate: Date, mission: MissionConfig, competitionID: UUID?, isPractice: Bool = false) {
        self.alarm = alarm
        self.fireDate = fireDate
        self.mission = mission
        self.competitionID = competitionID
        self.isPractice = isPractice
        self.phase = competitionID != nil ? .live : .mission
    }
}

enum AppTab: Hashable { case home, alarms, room, friends, profile }

@MainActor
@Observable
final class AppModel {
    let store = LocalStore()
    let references = ReferenceStore()
    let alarmService = AlarmService()
    let backend = BackendService()
    let appLock = AppLockService()

    var tab: AppTab = .home
    var session: WakeSession?
    var toast: String?

    @ObservationIgnored private var lastReported: (progress: Double, date: Date) = (0, .distantPast)

    var stats: WakeStats { store.stats }
    var level: Level { stats.level }

    // MARK: - Réveils

    func save(_ alarm: WakeAlarm) async {
        store.upsert(alarm)
        await resync()
    }

    func delete(_ alarm: WakeAlarm) async {
        store.delete(alarm.id)
        await resync()
    }

    func setEnabled(_ alarm: WakeAlarm, _ enabled: Bool) async {
        var a = alarm
        a.isEnabled = enabled
        await save(a)
    }

    func resync() async {
        await alarmService.sync(store.alarms)
        appLock.sync(store.alarms, maxMinutes: store.settings.appLockMaxMinutes)
    }

    var nextAlarm: (alarm: WakeAlarm, date: Date)? {
        let now = Date()
        return store.alarms
            .compactMap { a -> (alarm: WakeAlarm, date: Date)? in
                AlarmSchedule.nextFireDate(for: a, after: now).map { (alarm: a, date: $0) }
            }
            .min { $0.date < $1.date }
    }

    // MARK: - Détection d'un réveil qui sonne

    /// Appelé à l'ouverture de l'app : bouton « Mission » de l'alarme, alarme en train de sonner,
    /// ou réveil récent (< 90 min) dont la mission n'est pas faite.
    func checkForWake() {
        guard session == nil else { return }
        let now = Date()
        if let id = PendingLaunch.alarmID ?? alarmService.alertingAlarmID, let alarm = store.alarm(id) {
            PendingLaunch.alarmID = nil
            let fire = AlarmSchedule.lastFireDate(hour: alarm.hour, minute: alarm.minute, weekdays: alarm.weekdays,
                                                  onOrBefore: now, lookback: 3 * 3600) ?? now
            if store.record(alarmID: alarm.id, alarmAt: fire)?.isSuccess != true {
                start(alarm: alarm, fireDate: fire)
                return
            }
        }
        for alarm in store.alarms where alarm.isEnabled {
            guard let fire = AlarmSchedule.lastFireDate(hour: alarm.hour, minute: alarm.minute, weekdays: alarm.weekdays,
                                                        onOrBefore: now, lookback: 90 * 60),
                  fire >= alarm.createdAt,
                  store.record(alarmID: alarm.id, alarmAt: fire)?.isSuccess != true else { continue }
            start(alarm: alarm, fireDate: fire)
            return
        }
    }

    func start(alarm: WakeAlarm, fireDate: Date) {
        var mission = alarm.mission
        var title: String?
        if let compID = alarm.competitionID, let comp = backend.competitions.first(where: { $0.id == compID }) {
            let assigned = comp.members?.first { $0.userID == backend.userID }?.assignedMission
            mission = CompetitionRules.resolveMission(mode: comp.mode, competitionMission: comp.mission,
                                                      assignedMission: assigned, personalMission: alarm.mission)
            title = comp.title
        }
        let s = WakeSession(alarm: alarm, fireDate: fireDate, mission: mission, competitionID: alarm.competitionID)
        s.competitionTitle = title
        // Enregistre le réveil (heure de réveil = ouverture de l'app).
        let existing = store.record(alarmID: alarm.id, alarmAt: fireDate)
        s.recordID = existing?.id ?? UUID()
        if existing == nil {
            store.upsert(WakeRecord(id: s.recordID, alarmID: alarm.id, alarmAt: fireDate, wokeAt: Date(), mission: mission,
                                    competitionTitle: title))
        }
        if alarm.locksApps { appLock.lockNow() }
        session = s
        lastReported = (0, .distantPast)

        if let compID = alarm.competitionID {
            Task { await joinRound(s, competitionID: compID) }
        }
    }

    /// Mission d'entraînement : aucun enregistrement, aucune compétition.
    /// Présentée par l'écran appelant (pas par la racine, qui peut être masquée par une feuille).
    func practice(_ mission: MissionConfig) -> WakeSession {
        WakeSession(alarm: nil, fireDate: Date(), mission: mission, competitionID: nil, isPractice: true)
    }

    private func joinRound(_ s: WakeSession, competitionID: UUID) async {
        guard backend.isSignedIn else {
            s.warning = "Hors ligne : connecte-toi pour que ta manche compte face à tes amis."
            s.phase = .mission
            return
        }
        do {
            s.roundID = try await backend.startRound(competitionID: competitionID, alarmAt: s.fireDate)
            if var r = store.records.first(where: { $0.id == s.recordID }) {
                r.roundID = s.roundID
                store.upsert(r)
            }
        } catch {
            s.warning = "Impossible de rejoindre la manche (\(error.localizedDescription)). Ta mission compte en solo."
            s.phase = .mission
        }
    }

    // MARK: - Mission

    func reportProgress(_ progress: MissionProgress, in s: WakeSession) {
        guard let roundID = s.roundID else { return }
        let now = Date()
        guard progress.fraction - lastReported.progress >= 0.1 || now.timeIntervalSince(lastReported.date) > 3 else { return }
        lastReported = (progress.fraction, now)
        Task { await backend.reportProgress(roundID: roundID, progress: progress.fraction, mission: progress.mission) }
    }

    /// Mission réellement validée par un validateur.
    func complete(_ progress: MissionProgress, in s: WakeSession) async {
        // Garde-fou : jamais de mission « terminée » sans validation réelle.
        guard progress.isValidated else { return }
        Haptics.success()
        if s.isPractice {
            s.result = .init(success: true, rank: nil, participants: 1, duration: progress.duration, xpGained: 0,
                             newLevel: nil, unlocked: [], winnerName: nil)
            s.phase = .result
            return
        }

        let oldStats = store.stats
        var rank: Int?
        var participants = 1
        var winner: String?
        if let roundID = s.roundID {
            do {
                rank = try await backend.completeMission(roundID: roundID)
                let round = try? await backend.round(roundID)
                participants = round?.results?.count ?? 1
                winner = round?.results?.first { $0.rank == 1 }?.profile?.username
            } catch {
                s.warning = "Mission validée, mais le serveur n'a pas pu l'enregistrer : \(error.localizedDescription)"
            }
        }

        if var record = store.records.first(where: { $0.id == s.recordID }) {
            record.completedAt = Date()
            record.rank = rank
            record.participants = participants
            store.upsert(record)
        }
        if let alarm = s.alarm {
            alarmService.stopRinging(alarm.id)
            if alarm.locksApps { appLock.unlock() }
            // Réveil unique : désactivé après usage.
            if !alarm.isRepeating { await setEnabled(alarm, false) }
        }

        let newStats = store.stats
        let unlocked = Unlocks.newlyUnlocked(from: oldStats.level.number, to: newStats.level.number)
        s.result = .init(success: true, rank: rank, participants: participants,
                         duration: Date().timeIntervalSince(s.fireDate),
                         xpGained: newStats.xp - oldStats.xp,
                         newLevel: newStats.level.number > oldStats.level.number ? newStats.level.number : nil,
                         unlocked: unlocked.accessories.map(\.title) + unlocked.decorations.map(\.title),
                         winnerName: winner)
        s.phase = .result
    }

    /// Abandon : le réveil compte comme raté. Le verrouillage d'apps reste actif
    /// jusqu'à la fin de sa fenêtre (c'est le principe).
    func abandon(_ s: WakeSession) {
        if !s.isPractice, let alarm = s.alarm {
            alarmService.stopRinging(alarm.id)
        }
        if session === s { session = nil }
    }

    func closeSession() {
        session = nil
        Task { await backend.refreshAll() }
    }

    // MARK: - Compétitions

    /// Crée (ou met à jour) le réveil local d'une compétition.
    func ensureAlarm(for competition: Competition, mission: MissionConfig) async {
        var alarm = store.alarm(forCompetition: competition.id) ?? WakeAlarm(competitionID: competition.id)
        alarm.hour = competition.hour
        alarm.minute = competition.minute
        alarm.weekdays = competition.weekdaySet
        alarm.label = "🏁 \(competition.title)"
        alarm.mission = mission
        alarm.isEnabled = true
        await save(alarm)
    }

    func acceptInvite(_ invite: CompetitionInvite, personalMission: MissionConfig) async throws {
        try await backend.respond(to: invite, accept: true)
        let mission = CompetitionRules.resolveMission(mode: invite.competition.mode, competitionMission: invite.competition.mission,
                                                      assignedMission: invite.assignedMission, personalMission: personalMission)
        await ensureAlarm(for: invite.competition, mission: mission)
    }

    func leave(_ competition: Competition) async throws {
        try await backend.leave(competition)
        if let alarm = store.alarm(forCompetition: competition.id) { await delete(alarm) }
    }
}

/// Repli notifications : un tap sur la notification ouvre la mission.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if let id = (response.notification.request.content.userInfo["alarmID"] as? String).flatMap(UUID.init(uuidString:)) {
            await MainActor.run { PendingLaunch.alarmID = id }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}
