import Foundation

/// Code d'invitation à une compétition : 10 caractères, même alphabet sans
/// ambiguïté que le code ami (pas de 0/O, 1/I/L). Généré par le serveur.
public enum InviteCode {
    public static let length = 10
    public static let alphabet = Set("ABCDEFGHJKMNPQRSTUVWXYZ23456789")

    /// Majuscules, sans espaces ni tirets (miroir du nettoyage côté serveur).
    public static func normalize(_ raw: String) -> String {
        String(raw.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) })
    }

    public static func isValid(_ raw: String) -> Bool {
        let c = normalize(raw)
        return c.count == length && c.allSatisfy(alphabet.contains)
    }

    /// Affichage lisible : « ABCDE-FGHJK ».
    public static func formatted(_ raw: String) -> String {
        let c = normalize(raw)
        guard c.count == length else { return c }
        return "\(c.prefix(5))-\(c.suffix(5))"
    }
}

/// Liens que l'app sait ouvrir.
///
/// - Universal Link : `https://<domaine>/invite/<CODE>` (ouvre l'app si installée,
///   sinon la page web d'invitation) ;
/// - schéma maison : `debout://invite/<CODE>` (bouton « Ouvrir dans DEBOUT » de la page web) ;
/// - `https://<domaine>/friend/<CODEAMI>` et `debout://friend/<CODEAMI>` : ajout d'ami.
public enum DeepLink: Equatable, Sendable {
    case invite(code: String)
    case friend(code: String)

    public static let scheme = "debout"

    /// - Parameter allowedHosts: domaines d'Universal Links acceptés (ex. `debout.app`).
    public static func parse(_ url: URL, allowedHosts: Set<String>) -> DeepLink? {
        let parts: [String]
        switch url.scheme?.lowercased() {
        case scheme:
            // debout://invite/CODE → host = invite, path = /CODE
            parts = ([url.host ?? ""] + url.pathComponents.filter { $0 != "/" }).filter { !$0.isEmpty }
        case "https":
            guard let host = url.host?.lowercased(),
                  allowedHosts.contains(host) || allowedHosts.contains(where: { host == "www.\($0)" }) else { return nil }
            parts = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
        default:
            return nil
        }
        guard parts.count >= 2 else {
            // Paramètre de requête accepté aussi : https://debout.app/invite?code=XXXX
            if parts.first?.lowercased() == "invite",
               let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "code" })?.value,
               InviteCode.isValid(q) {
                return .invite(code: InviteCode.normalize(q))
            }
            return nil
        }
        let kind = parts[0].lowercased(), value = parts[1]
        switch kind {
        case "invite", "i":
            return InviteCode.isValid(value) ? .invite(code: InviteCode.normalize(value)) : nil
        case "friend", "f":
            return FriendCode.isValid(value) ? .friend(code: FriendCode.normalize(value)) : nil
        default:
            return nil
        }
    }

    /// Lien public partageable (Universal Link).
    public func universalURL(host: String) -> URL? {
        switch self {
        case .invite(let code): URL(string: "https://\(host)/invite/\(code)")
        case .friend(let code): URL(string: "https://\(host)/friend/\(code)")
        }
    }

    public var appURL: URL? {
        switch self {
        case .invite(let code): URL(string: "\(Self.scheme)://invite/\(code)")
        case .friend(let code): URL(string: "\(Self.scheme)://friend/\(code)")
        }
    }
}

/// Code collé depuis le presse-papiers ou tapé : accepte un lien complet,
/// un code d'invitation (10) ou un code ami (8).
public enum PastedCode {
    public static func interpret(_ text: String, allowedHosts: Set<String>) -> DeepLink? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Un lien peut être noyé dans un message (« Rejoins-moi sur DEBOUT : https://… »).
        for token in trimmed.split(whereSeparator: { $0.isWhitespace }) {
            if let url = URL(string: String(token)), url.scheme != nil,
               let link = DeepLink.parse(url, allowedHosts: allowedHosts) { return link }
        }
        if InviteCode.isValid(trimmed) { return .invite(code: InviteCode.normalize(trimmed)) }
        if FriendCode.isValid(trimmed) { return .friend(code: FriendCode.normalize(trimmed)) }
        return nil
    }
}
