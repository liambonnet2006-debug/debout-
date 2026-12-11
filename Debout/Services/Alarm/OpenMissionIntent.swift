import AppIntents
import Foundation

/// Bouton « Mission » de l'alarme : ouvre l'app directement sur la mission.
struct OpenMissionIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Lancer la mission"
    static var description = IntentDescription("Ouvre Debout sur la mission du réveil.")
    static var openAppWhenRun = true

    @Parameter(title: "Réveil")
    var alarmID: String

    init(alarmID: String) { self.alarmID = alarmID }
    init() { self.alarmID = "" }

    @MainActor
    func perform() async throws -> some IntentResult {
        PendingLaunch.alarmID = UUID(uuidString: alarmID)
        return .result()
    }
}

/// Boîte aux lettres entre l'intent et l'app (même processus).
@MainActor
enum PendingLaunch {
    static var alarmID: UUID? {
        didSet { NotificationCenter.default.post(name: .deboutPendingLaunch, object: nil) }
    }
}

extension Notification.Name {
    static let deboutPendingLaunch = Notification.Name("deboutPendingLaunch")
}
