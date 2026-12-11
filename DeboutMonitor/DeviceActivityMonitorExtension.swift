import DeviceActivity
import FamilyControls
import ManagedSettings

/// Extension lancée par iOS au début / à la fin de chaque intervalle programmé,
/// même quand Debout est fermée. Elle pose ou retire le bouclier sur les apps choisies.
final class DeviceActivityMonitorExtension: DeviceActivityMonitor {
    override func intervalDidStart(for activity: DeviceActivityName) {
        super.intervalDidStart(for: activity)
        guard activity.rawValue.hasPrefix("debout."), let selection = SharedLockState.loadSelection() else { return }
        SharedLockState.applyShield(selection)
    }

    override func intervalDidEnd(for activity: DeviceActivityName) {
        super.intervalDidEnd(for: activity)
        guard activity.rawValue.hasPrefix("debout.") else { return }
        // Filet de sécurité : jamais de verrouillage au-delà de la fenêtre prévue.
        SharedLockState.clearShield()
    }
}
