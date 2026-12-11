import Foundation
import FamilyControls
import ManagedSettings

// Fichier partagé entre l'app et l'extension DeboutMonitor
// (inclus dans les deux cibles, cf. project.yml).

extension ManagedSettingsStore.Name {
    static let debout = Self("debout.wake")
}

enum SharedLockState {
    private static let selectionKey = "debout.lock.selection"
    private static let activeKey = "debout.lock.active"

    private static var defaults: UserDefaults {
        let group = Bundle.main.object(forInfoDictionaryKey: "DeboutAppGroup") as? String
        return group.flatMap(UserDefaults.init(suiteName:)) ?? .standard
    }

    static func saveSelection(_ selection: FamilyActivitySelection) {
        if let data = try? JSONEncoder().encode(selection) { defaults.set(data, forKey: selectionKey) }
    }

    static func loadSelection() -> FamilyActivitySelection? {
        guard let data = defaults.data(forKey: selectionKey) else { return nil }
        return try? JSONDecoder().decode(FamilyActivitySelection.self, from: data)
    }

    static func applyShield(_ selection: FamilyActivitySelection) {
        let store = ManagedSettingsStore(named: .debout)
        store.shield.applications = selection.applicationTokens.isEmpty ? nil : selection.applicationTokens
        store.shield.applicationCategories = selection.categoryTokens.isEmpty ? nil : .specific(selection.categoryTokens)
        store.shield.webDomains = selection.webDomainTokens.isEmpty ? nil : selection.webDomainTokens
        defaults.set(true, forKey: activeKey)
    }

    static func clearShield() {
        ManagedSettingsStore(named: .debout).clearAllSettings()
        defaults.set(false, forKey: activeKey)
    }

    static var isShieldActive: Bool { defaults.bool(forKey: activeKey) }
}
