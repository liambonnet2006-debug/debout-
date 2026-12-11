import Foundation

/// Valeurs injectées depuis Config/*.xcconfig via Info.plist.
enum AppConfig {
    private static func value(_ key: String) -> String? {
        guard let v = Bundle.main.object(forInfoDictionaryKey: key) as? String,
              !v.isEmpty, !v.hasPrefix("$(") else { return nil }
        return v
    }

    static var supabaseURL: URL? {
        guard let host = value("DeboutSupabaseHost") else { return nil }
        return URL(string: "https://\(host)")
    }

    static var supabaseAnonKey: String? { value("DeboutSupabaseAnonKey") }

    /// Le multijoueur n'est actif que si Supabase est configuré.
    static var isBackendConfigured: Bool { supabaseURL != nil && supabaseAnonKey != nil }

    static var appGroupID: String? { value("DeboutAppGroup") }

    /// Conteneur partagé avec l'extension (ou Application Support si l'App Group manque).
    static var sharedContainer: URL {
        if let id = appGroupID, let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) {
            return url
        }
        let url = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static var sharedDefaults: UserDefaults {
        appGroupID.flatMap(UserDefaults.init(suiteName:)) ?? .standard
    }
}
