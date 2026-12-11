import Foundation
import DeboutCore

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

    /// Garde-fou : une clé secrète (service_role / sb_secret_) donnerait tous les droits
    /// à quiconque extrait l'app. L'app refuse de l'utiliser.
    static func isSecretKey(_ key: String) -> Bool {
        if key.hasPrefix("sb_secret_") { return true }
        let parts = key.split(separator: ".")
        guard parts.count == 3 else { return false }
        var b64 = String(parts[1]).replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64), let payload = String(data: data, encoding: .utf8) else { return false }
        return payload.contains("service_role")
    }

    /// Le multijoueur n'est actif que si Supabase est configuré.
    static var isBackendConfigured: Bool { supabaseURL != nil && supabaseAnonKey != nil }

    /// Domaine des liens d'invitation (Universal Links), ex. `debout.app`.
    /// Doit correspondre à l'entitlement `applinks:` et au site qui sert le fichier AASA.
    static var inviteHost: String? { value("DeboutInviteDomain") }

    /// Domaines acceptés pour les liens entrants.
    static var allowedLinkHosts: Set<String> { Set([inviteHost].compactMap { $0?.lowercased() }) }

    /// Identifiant App Store (numérique) une fois l'app créée dans App Store Connect.
    static var appStoreID: String? { value("DeboutAppStoreID") }

    static var appStoreURL: URL? {
        appStoreID.flatMap { URL(string: "https://apps.apple.com/app/id\($0)") }
    }

    static var appVersion: AppVersion {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String).flatMap(AppVersion.init) ?? AppVersion(0)
    }

    static var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
    }

    static var privacyPolicyURL: URL? {
        inviteHost.flatMap { URL(string: "https://\($0)/privacy") }
    }

    /// Verrouillage d'apps (Screen Time) inclus dans cette build : dépend de la variante de
    /// signature (l'entitlement Family Controls n'est présent que dans la variante « Full »).
    static var isScreenTimeAvailable: Bool { value("DeboutScreenTimeEnabled") == "YES" }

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
