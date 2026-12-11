import Foundation

/// Version marketing « MAJEUR.MINEUR.CORRECTIF » (CFBundleShortVersionString).
public struct AppVersion: Comparable, Hashable, Codable, CustomStringConvertible, Sendable {
    public var major: Int, minor: Int, patch: Int

    public init(_ major: Int, _ minor: Int = 0, _ patch: Int = 0) {
        self.major = major; self.minor = minor; self.patch = patch
    }

    /// Tolérant : « 1.2 » = 1.2.0, « 1.2.3-beta » = 1.2.3. Nil si illisible.
    public init?(_ string: String) {
        let core = string.trimmingCharacters(in: .whitespaces).split(separator: "-").first.map(String.init) ?? ""
        let nums = core.split(separator: ".").map { Int($0) }
        guard !nums.isEmpty, nums.count <= 3, nums.allSatisfy({ $0 != nil && $0! >= 0 }) else { return nil }
        let n = nums.map { $0! } + [0, 0]
        self.init(n[0], n[1], n[2])
    }

    public var description: String { "\(major).\(minor).\(patch)" }

    public static func < (a: Self, b: Self) -> Bool {
        (a.major, a.minor, a.patch) < (b.major, b.minor, b.patch)
    }

    public init(from decoder: Decoder) throws {
        let s = try decoder.singleValueContainer().decode(String.self)
        guard let v = AppVersion(s) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Version illisible : \(s)"))
        }
        self = v
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(description)
    }
}

/// Configuration distante (table `app_config`), lue au lancement.
/// Ne contient que des données : aucun code n'est téléchargé (règle App Store 2.5.2).
public struct RemoteAppConfig: Codable, Hashable, Sendable {
    /// Version de l'API (schéma SQL) exposée par le serveur.
    public var apiVersion: Int
    public var minSupportedVersion: String
    public var latestVersion: String
    public var appStoreURL: String?
    public var maintenanceMessage: String?
    /// Interrupteurs de fonctionnalités (ex. `"invites": true`).
    public var features: [String: Bool]

    enum CodingKeys: String, CodingKey {
        case apiVersion = "api_version", minSupportedVersion = "min_supported_version",
             latestVersion = "latest_version", appStoreURL = "app_store_url",
             maintenanceMessage = "maintenance_message", features
    }

    public init(apiVersion: Int, minSupportedVersion: String, latestVersion: String,
                appStoreURL: String? = nil, maintenanceMessage: String? = nil, features: [String: Bool] = [:]) {
        self.apiVersion = apiVersion
        self.minSupportedVersion = minSupportedVersion
        self.latestVersion = latestVersion
        self.appStoreURL = appStoreURL
        self.maintenanceMessage = maintenanceMessage
        self.features = features
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        apiVersion = try c.decodeIfPresent(Int.self, forKey: .apiVersion) ?? 1
        minSupportedVersion = try c.decodeIfPresent(String.self, forKey: .minSupportedVersion) ?? "0.0.0"
        latestVersion = try c.decodeIfPresent(String.self, forKey: .latestVersion) ?? "0.0.0"
        appStoreURL = try c.decodeIfPresent(String.self, forKey: .appStoreURL)
        maintenanceMessage = try c.decodeIfPresent(String.self, forKey: .maintenanceMessage)
        features = (try? c.decodeIfPresent([String: Bool].self, forKey: .features)) ?? [:]
    }

    /// Une fonctionnalité absente de la configuration est considérée active
    /// (le serveur ne peut que désactiver ce que l'app connaît déjà).
    public func isEnabled(_ feature: String) -> Bool { features[feature] ?? true }
}

public enum UpdatePolicy: Equatable, Sendable {
    case upToDate
    /// Une version plus récente existe : bandeau discret.
    case recommended(latest: AppVersion)
    /// La version installée n'est plus compatible avec le serveur : écran bloquant.
    case required(minimum: AppVersion)
    /// L'app est plus récente que ce que le serveur annonce (build de test) : rien à faire.
    case ahead

    /// Plus haute version d'API que cette app sait utiliser.
    public static let supportedAPIVersion = 2

    public static func evaluate(installed: AppVersion, config: RemoteAppConfig) -> UpdatePolicy {
        let minimum = AppVersion(config.minSupportedVersion) ?? AppVersion(0)
        let latest = AppVersion(config.latestVersion) ?? AppVersion(0)
        if installed < minimum { return .required(minimum: minimum) }
        // Serveur passé à une API que cette version ne connaît pas encore.
        if config.apiVersion > supportedAPIVersion, latest > installed { return .required(minimum: latest) }
        if installed < latest { return .recommended(latest: latest) }
        if installed > latest { return .ahead }
        return .upToDate
    }
}
