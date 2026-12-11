import Foundation
import FamilyControls
import ManagedSettings
import DeviceActivity
import DeboutCore

/// Verrouillage d'apps jusqu'à la fin de la mission, via l'API Screen Time d'Apple.
///
/// Fonctionnement :
/// 1. l'utilisateur choisit les apps avec `FamilyActivityPicker` (jetons opaques : Debout
///    ne connaît jamais le nom des apps choisies) ;
/// 2. pour chaque réveil concerné, un `DeviceActivitySchedule` démarre à l'heure du réveil ;
/// 3. l'extension `DeboutMonitor` applique le « bouclier » au début de l'intervalle,
///    même si Debout est fermée ;
/// 4. l'app retire le bouclier dès que la mission est validée ; sinon il tombe
///    automatiquement à la fin de l'intervalle (sécurité, 2 h par défaut).
///
/// Nécessite l'entitlement `com.apple.developer.family-controls` (compte développeur payant ;
/// demande spécifique à Apple pour la distribution TestFlight/App Store).
@MainActor
@Observable
final class AppLockService {
    var selection = FamilyActivitySelection() {
        didSet { SharedLockState.saveSelection(selection) }
    }
    private(set) var isAuthorized = false
    private(set) var lastError: String?

    @ObservationIgnored private let center = DeviceActivityCenter()

    init() {
        selection = SharedLockState.loadSelection() ?? FamilyActivitySelection()
        isAuthorized = AuthorizationCenter.shared.authorizationStatus == .approved
    }

    var hasSelection: Bool {
        !selection.applicationTokens.isEmpty || !selection.categoryTokens.isEmpty || !selection.webDomainTokens.isEmpty
    }

    var selectionSummary: String {
        let apps = selection.applicationTokens.count, cats = selection.categoryTokens.count
        if apps == 0 && cats == 0 { return "Aucune app choisie" }
        var parts: [String] = []
        if apps > 0 { parts.append("\(apps) app\(apps > 1 ? "s" : "")") }
        if cats > 0 { parts.append("\(cats) catégorie\(cats > 1 ? "s" : "")") }
        return parts.joined(separator: " · ")
    }

    func requestAuthorization() async {
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            lastError = nil
        } catch {
            lastError = "Screen Time indisponible : \(error.localizedDescription). Cette fonction nécessite l'entitlement Family Controls."
        }
        isAuthorized = AuthorizationCenter.shared.authorizationStatus == .approved
    }

    /// Reprogramme les surveillances pour tous les réveils qui verrouillent des apps.
    func sync(_ alarms: [WakeAlarm], maxMinutes: Int) {
        center.stopMonitoring()
        guard isAuthorized, hasSelection else { return }
        let duration = max(15, min(maxMinutes, 6 * 60))
        for alarm in alarms where alarm.isEnabled && alarm.locksApps {
            let days: [Weekday?] = alarm.weekdays.isEmpty ? [nil] : Array(alarm.weekdays)
            for day in days {
                let startMinutes = alarm.hour * 60 + alarm.minute
                // L'intervalle ne peut pas franchir minuit : on le tronque à 23:59.
                let endMinutes = min(startMinutes + duration, 23 * 60 + 59)
                guard endMinutes - startMinutes >= 15 else { continue }
                var start = DateComponents(hour: alarm.hour, minute: alarm.minute)
                var end = DateComponents(hour: endMinutes / 60, minute: endMinutes % 60)
                if let day { start.weekday = day.rawValue; end.weekday = day.rawValue }
                let schedule = DeviceActivitySchedule(intervalStart: start, intervalEnd: end, repeats: day != nil)
                let name = DeviceActivityName("debout.\(alarm.id.uuidString).\(day?.rawValue ?? 0)")
                do {
                    try center.startMonitoring(name, during: schedule)
                } catch {
                    lastError = "Programmation du verrouillage impossible : \(error.localizedDescription)"
                }
            }
        }
    }

    /// Verrouille immédiatement (ex. réveil en cours détecté app ouverte).
    func lockNow() {
        guard isAuthorized, hasSelection else { return }
        SharedLockState.applyShield(selection)
    }

    /// Mission validée : on lève le bouclier.
    func unlock() {
        SharedLockState.clearShield()
    }

    var isLocked: Bool { SharedLockState.isShieldActive }
}
