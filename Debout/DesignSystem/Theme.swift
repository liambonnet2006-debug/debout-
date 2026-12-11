import SwiftUI
import UIKit
import DeboutCore

/// Identité visuelle « Debout » : lever de soleil (orange/ambre) sur nuit bleue,
/// formes arrondies, boutons en relief façon jeu mobile.
enum Theme {
    static let sunrise = Color(hex: "#FF7A45")
    static let amber = Color(hex: "#FFC53D")
    static let night = Color(hex: "#1F2340")
    static let nightSoft = Color(hex: "#2C3160")
    static let indigo = Color(hex: "#3D4A8F")
    static let mint = Color(hex: "#36CFC9")
    static let success = Color(hex: "#52C41A")
    static let danger = Color(hex: "#FF4D4F")
    static let cream = Color(hex: "#FFF6EC")
    static let card = Color(.secondarySystemGroupedBackground)
    static let background = Color(.systemGroupedBackground)

    static let sunriseGradient = LinearGradient(colors: [amber, sunrise], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let nightGradient = LinearGradient(colors: [night, nightSoft], startPoint: .top, endPoint: .bottom)

    static let corner: CGFloat = 22

    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    /// Dégradé de ciel selon l'heure (utilisé en fond d'écran d'accueil et en 3D).
    static func skyColors(for date: Date = Date()) -> [Color] {
        let h = Calendar.current.component(.hour, from: date)
        switch h {
        case 5..<9: return [Color(hex: "#FFB38A"), Color(hex: "#FFDCA8")]
        case 9..<17: return [Color(hex: "#7EC8FF"), Color(hex: "#CDEBFF")]
        case 17..<21: return [Color(hex: "#FF8A65"), Color(hex: "#7B61FF")]
        default: return [Color(hex: "#151935"), Color(hex: "#2C3160")]
        }
    }
}

extension Color {
    init(hex: String) {
        let (r, g, b) = HexColor(hex).rgb
        self.init(.sRGB, red: r, green: g, blue: b, opacity: 1)
    }
    init(_ hex: HexColor) { self.init(hex: hex.hex) }
}

extension UIColor {
    convenience init(_ hex: HexColor, alpha: CGFloat = 1) {
        let (r, g, b) = hex.rgb
        self.init(red: r, green: g, blue: b, alpha: alpha)
    }
}

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func thud() { UIImpactFeedbackGenerator(style: .heavy).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func error() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}
