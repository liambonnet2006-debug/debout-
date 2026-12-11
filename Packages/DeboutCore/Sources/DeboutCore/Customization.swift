import Foundation

/// Couleur RGB stockée en hexadécimal (« #FF8A3D ») pour rester Codable et portable.
public struct HexColor: Codable, Hashable, Sendable, ExpressibleByStringLiteral {
    public var hex: String
    public init(_ hex: String) { self.hex = hex }
    public init(stringLiteral value: String) { self.hex = value }

    /// Composantes 0…1 ; noir si la chaîne est invalide.
    public var rgb: (r: Double, g: Double, b: Double) {
        let s = hex.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return (0, 0, 0) }
        return (Double((v >> 16) & 0xFF) / 255, Double((v >> 8) & 0xFF) / 255, Double(v & 0xFF) / 255)
    }
}

public enum HairStyle: String, Codable, CaseIterable, Identifiable, Sendable {
    case short, tuft, bun, bald
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .short: "Court"
        case .tuft: "Mèche"
        case .bun: "Chignon"
        case .bald: "Rasé"
        }
    }
}

public enum Accessory: String, Codable, CaseIterable, Identifiable, Sendable {
    case none, cap, glasses, headphones, beanie, crown
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .none: "Aucun"
        case .cap: "Casquette"
        case .glasses: "Lunettes"
        case .headphones: "Casque"
        case .beanie: "Bonnet"
        case .crown: "Couronne"
        }
    }
    public var requiredLevel: Int {
        switch self {
        case .none, .cap: 1
        case .glasses: 2
        case .headphones: 4
        case .beanie: 6
        case .crown: 10
        }
    }
}

public enum Decoration: String, Codable, CaseIterable, Identifiable, Sendable {
    case plant, lamp, rug, poster, shelf, trophy, neon
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .plant: "Plante"
        case .lamp: "Lampe"
        case .rug: "Tapis"
        case .poster: "Poster"
        case .shelf: "Étagère"
        case .trophy: "Trophée"
        case .neon: "Néon"
        }
    }
    public var requiredLevel: Int {
        switch self {
        case .plant, .lamp: 1
        case .rug: 2
        case .poster: 3
        case .shelf: 5
        case .trophy: 7
        case .neon: 9
        }
    }
}

public struct AvatarConfig: Codable, Hashable, Sendable {
    public var skin: HexColor
    public var hair: HexColor
    public var outfit: HexColor
    public var pants: HexColor
    public var hairStyle: HairStyle
    public var accessory: Accessory

    public init(skin: HexColor = "#F2C29B", hair: HexColor = "#3B2A20", outfit: HexColor = "#FF7A45",
                pants: HexColor = "#3D4A8F", hairStyle: HairStyle = .short, accessory: Accessory = .none) {
        self.skin = skin
        self.hair = hair
        self.outfit = outfit
        self.pants = pants
        self.hairStyle = hairStyle
        self.accessory = accessory
    }

    public static let skinPalette: [HexColor] = ["#FBD9BE", "#F2C29B", "#D9A06F", "#B07A4F", "#7E5233", "#4E3322"]
    public static let hairPalette: [HexColor] = ["#1E1A18", "#3B2A20", "#8A5A2B", "#E3B35C", "#D9534F", "#7B61FF"]
    public static let outfitPalette: [HexColor] = ["#FF7A45", "#FFC53D", "#36CFC9", "#597EF7", "#9254DE", "#F759AB", "#73D13D"]
    public static let pantsPalette: [HexColor] = ["#3D4A8F", "#2B2D42", "#6B4F3A", "#4A7856", "#8C8C8C"]

    /// Avatar par défaut dérivé de façon stable d'un identifiant (pour les amis sans avatar).
    public static func seeded(_ id: UUID) -> AvatarConfig {
        var rng = SeededGenerator(seed: UInt64(truncatingIfNeeded: id.uuidString.hashValueStable))
        return AvatarConfig(skin: skinPalette.randomElement(using: &rng)!, hair: hairPalette.randomElement(using: &rng)!,
                            outfit: outfitPalette.randomElement(using: &rng)!, pants: pantsPalette.randomElement(using: &rng)!,
                            hairStyle: HairStyle.allCases.randomElement(using: &rng)!, accessory: .none)
    }
}

public struct RoomConfig: Codable, Hashable, Sendable {
    public var wall: HexColor
    public var floor: HexColor
    public var bed: HexColor
    public var blanket: HexColor
    public var decorations: Set<Decoration>

    public init(wall: HexColor = "#FFE7D1", floor: HexColor = "#C98B5E", bed: HexColor = "#8C5A3C",
                blanket: HexColor = "#5B8DEF", decorations: Set<Decoration> = [.plant, .lamp]) {
        self.wall = wall
        self.floor = floor
        self.bed = bed
        self.blanket = blanket
        self.decorations = decorations
    }

    public static let wallPalette: [HexColor] = ["#FFE7D1", "#DDEBFF", "#E8F7E4", "#F3E5FF", "#FFF4C2", "#2E3047"]
    public static let floorPalette: [HexColor] = ["#C98B5E", "#A46A43", "#E0C9A6", "#7A7F8C", "#5C4B6B"]
    public static let blanketPalette: [HexColor] = ["#5B8DEF", "#FF7A45", "#73D13D", "#F759AB", "#FFC53D", "#9254DE"]
}

public enum Unlocks {
    public static func isUnlocked(_ accessory: Accessory, level: Int) -> Bool { level >= accessory.requiredLevel }
    public static func isUnlocked(_ decoration: Decoration, level: Int) -> Bool { level >= decoration.requiredLevel }

    /// Récompenses débloquées en passant de `oldLevel` à `newLevel`.
    public static func newlyUnlocked(from oldLevel: Int, to newLevel: Int) -> (accessories: [Accessory], decorations: [Decoration]) {
        guard newLevel > oldLevel else { return ([], []) }
        let range = (oldLevel + 1)...newLevel
        return (Accessory.allCases.filter { range.contains($0.requiredLevel) },
                Decoration.allCases.filter { range.contains($0.requiredLevel) })
    }
}

extension String {
    /// Hash stable entre lancements (contrairement à `hashValue`) : FNV-1a 64 bits.
    var hashValueStable: UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for b in utf8 { h = (h ^ UInt64(b)) &* 0x0000_0100_0000_01B3 }
        return h
    }
}
