import Foundation

/// Code ami : 8 caractères sans caractères ambigus (pas de 0/O, 1/I/L),
/// affiché sous la forme « XXXX-XXXX ». Le serveur génère le même format
/// (cf. fonction SQL `generate_friend_code`).
public enum FriendCode {
    public static let alphabet = Array("ABCDEFGHJKMNPQRSTUVWXYZ23456789")
    public static let length = 8

    /// Normalise une saisie utilisateur : majuscules, sans espaces ni tirets.
    public static func normalize(_ input: String) -> String {
        input.uppercased().filter { !$0.isWhitespace && $0 != "-" }
    }

    public static func isValid(_ input: String) -> Bool {
        let n = normalize(input)
        return n.count == length && n.allSatisfy { alphabet.contains($0) }
    }

    public static func formatted(_ input: String) -> String {
        let n = normalize(input)
        guard n.count == length else { return n }
        return "\(n.prefix(4))-\(n.suffix(4))"
    }

    public static func random<G: RandomNumberGenerator>(using rng: inout G) -> String {
        String((0..<length).map { _ in alphabet.randomElement(using: &rng)! })
    }
}

/// Nom d'utilisateur : 3 à 20 caractères, lettres, chiffres, `_` et `.`.
public enum Username {
    public static func isValid(_ s: String) -> Bool {
        guard (3...20).contains(s.count) else { return false }
        return s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == ".") }
    }
}
