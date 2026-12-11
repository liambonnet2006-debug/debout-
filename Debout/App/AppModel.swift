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

/// Invitation ouverte depuis un lien, affichée en feuille.
struct InviteSheet: Identifiable, Hashable {
    let code: String
    var id: String { code }
}

/// Validation de mission qui n'a pas pu être envoyée (réseau). Réessayée au retour
/// du réseau. C'est l'heure de réception par le serveur qui compte pour le classement.
struct PendingCompletion: Codable, Hashable {
    var roundID: UUID
    var proof: MissionProof
    var recordID: UUID
}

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
    /// Invitation à afficher (lien ouvert, code collé).
    var inviteSheet: InviteSheet?
    /// Compétition à mettre en avant après avoir rejoint un lien.
    var highlightedCompetitionID: UUID?

    @ObservationIgnored private var lastReported: (progress: Double, date: Date) = (0, .distantPast)
    @ObservationIgnored private var heartbeatTask: Task<Void, Never>?
    @ObservationIgnored private var bootstrapped = false

    private static let pendingLinkKey = "pending.deeplink"
    private static let pendingCompletionsKey = "pending.completions"

    init() {
        alarmService.onNeedsResync = { [weak self] in
            Task { await self?.resync() }
        }
    }

    /// Lancement et retour au premier plan.
    func becameActive() async {
        alarmService.refreshReliability()
        if !bootstrapped {
            bootstrapped = true
            await resync()   // différentiel : ne touche que ce qui a changé
        }
        checkForWake()
        async let cfg: Void = backend.refreshRemoteConfig()
        async let all: Void = backend.refreshAll()
        _ = await (cfg, all)
        await reconcileCompetitionAlarms()
        await flushPendingCompletions()
        resumePendingLink()
    }

    // MARK: - Mises à jour

    var updatePolicy: UpdatePolicy {
        guard let cfg = backend.remoteConfig else { return .upToDate }
        return UpdatePolicy.evaluate(installed: AppConfig.appVersion, config: cfg)
    }

    var updateURL: URL? {
        backend.remoteConfig?.appStoreURL.flatMap(URL.init(string:)) ?? AppConfig.appStoreURL
    }

    // MARK: - Liens (Universal Links, schéma debout://, code collé)

    /// Lien en attente : conservé tant que l'utilisateur n'est pas prêt
    /// (onboarding, connexion), y compris si l'app est tuée entre-temps.
    private(set) var pendingLink: DeepLink? {
        get { AppConfig.sharedDefaults.string(forKey: Self.pendingLinkKey)
                .flatMap(URL.init(string:))
                .flatMap { DeepLink.parse($0, allowedHosts: []) } }
        set { AppConfig.sharedDefaults.set(newValue?.appURL?.absoluteString, forKey: Self.pendingLinkKey) }
    }

    @discardableResult
    func handle(url: URL) -> Bool {
        guard let link = DeepLink.parse(url, allowedHosts: AppConfig.allowedLinkHosts) else { return false }
        open(link)
        return true
    }

    func open(_ link: DeepLink) {
        pendingLink = link
        resumePendingLink()
    }

    /// Traite le lien en attente dès que possible.
    func resumePendingLink() {
        guard let link = pendingLink, store.settings.hasCompletedOnboarding, session == nil else { return }
        switch link {
        case .invite(let code):
            // L'aperçu s'affiche même sans compte ; on garde le lien jusqu'à la réponse.
            tab = .friends
            inviteSheet = InviteSheet(code: code)
        case .friend(let code):
            guard backend.isSignedIn else { tab = .friends; return }
            pendingLink = nil
            tab = .friends
            Task {
                do {
                    _ = try await backend.addFriend(code: code)
                    toast = "Demande d'ami envoyée ✅"
                } catch {
                    toast = error.localizedDescription
                }
            }
        }
    }

    /// Accepte une invitation par lien ; crée le réveil local de la compétition.
    func redeemInvite(code: String, personalMission: MissionConfig) async throws {
        let compID = try await backend.redeemInvitation(code: code)
        pendingLink = nil
        if let comp = backend.competitions.first(where: { $0.id == compID }) {
            let assigned = comp.members?.first { $0.userID == backend.userID }?.assignedMission
            let mission = CompetitionRules.resolveMission(mode: comp.mode, competitionMission: comp.mission,
                                                          assignedMission: assigned, personalMission: personalMission)
            await ensureAlarm(for: comp, mission: mission)
        }
        highlightedCompetitionID = compID
        tab = .friends
    }

    func declineInviteLink() {
        pendingLink = nil
        inviteSheet = nil
    }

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
        if AppConfig.isScreenTimeAvailable { appLock.sync(store.alarms, maxMinutes: store.settings.appLockMaxMinutes) }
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
            let fire = AlarmSchedule.lastFireDate(for: alarm, onOrBefore: now, lookback: 3 * 3600) ?? now
            if store.record(alarmID: alarm.id, alarmAt: fire)?.isSuccess != true {
                start(alarm: alarm, fireDate: fire)
                return
            }
        }
        for alarm in store.alarms where alarm.isEnabled {
            guard let fire = AlarmSchedule.lastFireDate(for: alarm, onOrBefore: now, lookback: 90 * 60),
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
        if alarm.locksApps, AppConfig.isScreenTimeAvailable { appLock.lockNow() }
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
            startHeartbeat(for: s)
        } catch {
            s.warning = "Impossible de rejoindre la manche : \(error.localizedDescription) Ta mission compte en solo."
            s.phase = .mission
        }
    }

    /// Signe de vie toutes les 30 s : les autres joueurs voient si tu es hors ligne.
    private func startHeartbeat(for s: WakeSession) {
        heartbeatTask?.cancel()
        guard let roundID = s.roundID else { return }
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.backend.heartbeat(roundID: roundID)
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    /// Passage à la mission : le serveur horodate le début (contrôle anti-triche de durée).
    func beginMission(_ s: WakeSession) {
        s.phase = .mission
    }

    /// Appelé par l'écran de mission une fois la mission définitive connue
    /// (après une éventuelle mission de secours).
    func missionDidStart(_ s: WakeSession) {
        guard let roundID = s.roundID, !s.isPractice else { return }
        let mission = s.mission
        Task {
            do { try await backend.startMission(roundID: roundID, mission: mission) }
            catch { s.warning = "Connexion instable : ta progression sera envoyée dès que possible." }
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
            let proof = MissionProof(progress: progress)
            do {
                rank = try await backend.completeMission(roundID: roundID, proof: proof)
                let round = try? await backend.round(roundID)
                participants = round?.results?.count ?? 1
                winner = round?.results?.first { $0.rank == 1 }?.profile?.username
            } catch BackendError.offline {
                enqueue(PendingCompletion(roundID: roundID, proof: proof, recordID: s.recordID))
                s.warning = "Pas de réseau : ta validation sera envoyée automatiquement dès le retour de la connexion. Le classement retiendra l'heure de réception par le serveur."
            } catch {
                s.warning = "Mission validée sur ton iPhone, mais refusée par le serveur : \(error.localizedDescription)"
            }
        }
        heartbeatTask?.cancel()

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
        heartbeatTask?.cancel()
        if !s.isPractice, let roundID = s.roundID {
            Task { try? await backend.abandon(roundID: roundID) }
        }
        if session === s { session = nil }
    }

    // MARK: - Validations en attente (hors ligne)

    private var pendingCompletions: [PendingCompletion] {
        get { AppConfig.sharedDefaults.data(forKey: Self.pendingCompletionsKey)
                .flatMap { try? JSONDecoder.debout.decode([PendingCompletion].self, from: $0) } ?? [] }
        set { AppConfig.sharedDefaults.set(try? JSONEncoder.debout.encode(newValue), forKey: Self.pendingCompletionsKey) }
    }

    private func enqueue(_ p: PendingCompletion) {
        pendingCompletions = pendingCompletions.filter { $0.roundID != p.roundID } + [p]
    }

    func flushPendingCompletions() async {
        guard backend.isSignedIn else { return }
        for p in pendingCompletions {
            do {
                let rank = try await backend.completeMission(roundID: p.roundID, proof: p.proof)
                if var r = store.records.first(where: { $0.id == p.recordID }) {
                    r.rank = rank
                    store.upsert(r)
                }
                pendingCompletions = pendingCompletions.filter { $0.roundID != p.roundID }
            } catch BackendError.offline {
                return   // toujours hors ligne : on réessaiera
            } catch {
                // Refus définitif (manche close, trop tard…) : on n'insiste pas.
                pendingCompletions = pendingCompletions.filter { $0.roundID != p.roundID }
                toast = "Une validation hors ligne a été refusée : \(error.localizedDescription)"
            }
        }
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
        alarm.timeZoneID = competition.timezone
        alarm.isEnabled = true
        await save(alarm)
    }

    /// Aligne les réveils locaux sur les compétitions du serveur : un défi annulé ou quitté
    /// ailleurs supprime son réveil ; un changement d'heure ou de fuseau est répercuté.
    func reconcileCompetitionAlarms() async {
        guard backend.isSignedIn, backend.competitionsLoaded else { return }
        var changed = false
        for alarm in store.alarms {
            guard let compID = alarm.competitionID else { continue }
            guard let comp = backend.competitions.first(where: { $0.id == compID }) else {
                store.delete(alarm.id)
                changed = true
                toast = "Le défi « \(alarm.label.replacingOccurrences(of: "🏁 ", with: "")) » a été annulé : son réveil est supprimé."
                continue
            }
            if alarm.hour != comp.hour || alarm.minute != comp.minute || alarm.weekdays != comp.weekdaySet
                || alarm.timeZoneID != comp.timezone {
                var a = alarm
                a.hour = comp.hour; a.minute = comp.minute; a.weekdays = comp.weekdaySet; a.timeZoneID = comp.timezone
                store.upsert(a)
                changed = true
            }
        }
        if changed { await resync() }
    }

    func cancel(_ competition: Competition) async throws {
        try await backend.cancel(competition)
        if let alarm = store.alarm(forCompetition: competition.id) { await delete(alarm) }
    }

    /// Suppression définitive du compte (serveur) ; les données locales sont conservées
    /// pour le mode solo, sauf les réveils de compétition.
    func deleteAccount() async throws {
        try await backend.deleteAccount()
        for alarm in store.alarms where alarm.competitionID != nil { store.delete(alarm.id) }
        pendingCompletions = []
        await resync()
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
