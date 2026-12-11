import Foundation
import Observation
import DeboutCore

/// Réglages de l'utilisateur.
struct UserSettings: Codable, Hashable {
    var photoMatchThreshold: Float = PhotoMatch.defaultThreshold
    var hapticsEnabled = true
    var hasCompletedOnboarding = false
    /// Durée max (minutes) du verrouillage d'apps si la mission n'est pas faite.
    var appLockMaxMinutes = 120
}

/// Données persistées localement (réveils, historique, personnalisation).
/// Stockées en JSON dans le conteneur de l'App Group, avec protection de fichier iOS
/// (chiffrées tant que l'iPhone n'a pas été déverrouillé une première fois).
struct LocalSnapshot: Codable {
    var alarms: [WakeAlarm] = []
    var records: [WakeRecord] = []
    var avatar = AvatarConfig()
    var room = RoomConfig()
    var settings = UserSettings()
}

@MainActor
@Observable
final class LocalStore {
    private(set) var alarms: [WakeAlarm] = []
    private(set) var records: [WakeRecord] = []
    var avatar = AvatarConfig() { didSet { save() } }
    var room = RoomConfig() { didSet { save() } }
    var settings = UserSettings() { didSet { save() } }

    @ObservationIgnored private let url: URL
    @ObservationIgnored private var loading = false

    init(url: URL = AppConfig.sharedContainer.appendingPathComponent("debout-store.json")) {
        self.url = url
        load()
    }

    // MARK: Réveils

    func upsert(_ alarm: WakeAlarm) {
        if let i = alarms.firstIndex(where: { $0.id == alarm.id }) { alarms[i] = alarm } else { alarms.append(alarm) }
        alarms.sort { ($0.hour, $0.minute) < ($1.hour, $1.minute) }
        save()
    }

    func delete(_ id: UUID) {
        alarms.removeAll { $0.id == id }
        save()
    }

    func alarm(_ id: UUID) -> WakeAlarm? { alarms.first { $0.id == id } }
    func alarm(forCompetition id: UUID) -> WakeAlarm? { alarms.first { $0.competitionID == id } }

    // MARK: Historique

    func upsert(_ record: WakeRecord) {
        if let i = records.firstIndex(where: { $0.id == record.id }) { records[i] = record } else { records.append(record) }
        save()
    }

    func record(alarmID: UUID, alarmAt: Date) -> WakeRecord? {
        records.first { $0.alarmID == alarmID && abs($0.alarmAt.timeIntervalSince(alarmAt)) < 60 }
    }

    var stats: WakeStats { WakeStats.compute(from: records) }

    // MARK: Persistance

    private func load() {
        loading = true
        defer { loading = false }
        guard let data = try? Data(contentsOf: url),
              let snap = try? JSONDecoder.debout.decode(LocalSnapshot.self, from: data) else { return }
        alarms = snap.alarms
        records = snap.records
        avatar = snap.avatar
        room = snap.room
        settings = snap.settings
    }

    private func save() {
        guard !loading else { return }
        let snap = LocalSnapshot(alarms: alarms, records: records, avatar: avatar, room: room, settings: settings)
        do {
            let data = try JSONEncoder.debout.encode(snap)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            print("LocalStore save error: \(error)")
        }
    }
}

extension JSONEncoder {
    static let debout: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()
}

extension JSONDecoder {
    static let debout: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
