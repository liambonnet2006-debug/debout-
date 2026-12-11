import SwiftUI
import DeboutCore

// MARK: - Boutons en relief (inspiration jeu mobile)

struct ChunkyButtonStyle: ButtonStyle {
    var color: Color = Theme.sunrise
    var shadow: Color = Color(hex: "#C9531F")
    var foreground: Color = .white

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .font(Theme.rounded(18, .heavy))
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(color)
                    .shadow(color: shadow, radius: 0, x: 0, y: pressed ? 1 : 5)
            )
            .offset(y: pressed ? 4 : 0)
            .animation(.spring(response: 0.2, dampingFraction: 0.6), value: pressed)
    }
}

extension ButtonStyle where Self == ChunkyButtonStyle {
    static var chunky: ChunkyButtonStyle { ChunkyButtonStyle() }
    static var chunkySecondary: ChunkyButtonStyle {
        ChunkyButtonStyle(color: Color(.systemBackground), shadow: Color(.systemGray4), foreground: Theme.indigo)
    }
    static var chunkySuccess: ChunkyButtonStyle {
        ChunkyButtonStyle(color: Theme.success, shadow: Color(hex: "#389E0D"))
    }
    static var chunkyIndigo: ChunkyButtonStyle {
        ChunkyButtonStyle(color: Theme.indigo, shadow: Color(hex: "#262F66"))
    }
}

// MARK: - Cartes

struct Card<Content: View>: View {
    var padding: CGFloat = 18
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
            .shadow(color: .black.opacity(0.06), radius: 12, y: 6)
    }
}

struct SectionTitle: View {
    let title: String
    var action: (title: String, run: () -> Void)?

    var body: some View {
        HStack {
            Text(title).font(Theme.rounded(20, .heavy))
            Spacer()
            if let action {
                Button(action.title, action: action.run).font(Theme.rounded(15, .semibold)).tint(Theme.sunrise)
            }
        }
    }
}

struct Pill: View {
    let text: String
    var symbol: String?
    var color: Color = Theme.sunrise

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol) }
            Text(text)
        }
        .font(Theme.rounded(12, .bold))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(color.opacity(0.15), in: Capsule())
        .foregroundStyle(color)
    }
}

// MARK: - Progression

struct ProgressRing: View {
    var progress: Double
    var lineWidth: CGFloat = 14
    var colors: [Color] = [Theme.amber, Theme.sunrise]

    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.08), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, progress)))
                .stroke(AngularGradient(colors: colors + [colors[0]], center: .center),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.5, dampingFraction: 0.8), value: progress)
        }
    }
}

struct XPBar: View {
    let level: Level

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Niv. \(level.number)").font(Theme.rounded(15, .heavy))
                Text(level.title).font(Theme.rounded(13, .semibold)).foregroundStyle(.secondary)
                Spacer()
                Text("\(level.xpIntoLevel)/\(level.xpForNextLevel) XP").font(Theme.rounded(12, .bold)).foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.08))
                    Capsule().fill(Theme.sunriseGradient)
                        .frame(width: max(12, geo.size.width * level.fraction))
                }
            }
            .frame(height: 12)
        }
    }
}

struct StatTile: View {
    let value: String
    let label: String
    var symbol: String
    var color: Color = Theme.sunrise

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: symbol).font(.system(size: 18, weight: .bold)).foregroundStyle(color)
            Text(value).font(Theme.rounded(26, .heavy)).contentTransition(.numericText())
            Text(label).font(Theme.rounded(12, .semibold)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

// MARK: - Avatar 2D (listes)

struct AvatarBadge: View {
    let avatar: AvatarConfig
    var size: CGFloat = 44
    var name: String?

    var body: some View {
        ZStack {
            Circle().fill(Color(avatar.outfit).gradient)
            Circle().fill(Color(avatar.skin)).frame(width: size * 0.56).offset(y: size * 0.04)
            if avatar.hairStyle != .bald {
                Capsule().fill(Color(avatar.hair)).frame(width: size * 0.56, height: size * 0.2).offset(y: -size * 0.2)
            }
            HStack(spacing: size * 0.12) {
                Circle().fill(.black).frame(width: size * 0.07)
                Circle().fill(.black).frame(width: size * 0.07)
            }
            .offset(y: size * 0.04)
        }
        .frame(width: size, height: size)
        .accessibilityLabel(name ?? "Avatar")
    }
}

struct EmptyStateView: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 40, weight: .bold)).foregroundStyle(Theme.sunrise.gradient)
            Text(title).font(Theme.rounded(18, .heavy))
            Text(message).font(Theme.rounded(14, .medium)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(28)
        .frame(maxWidth: .infinity)
    }
}

struct ErrorBanner: View {
    let message: String
    var body: some View {
        Label(message, systemImage: "exclamationmark.triangle.fill")
            .font(Theme.rounded(13, .semibold))
            .foregroundStyle(.white)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.danger, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Sélecteur de jours façon pastilles.
struct WeekdayPicker: View {
    @Binding var selection: Set<Weekday>

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Weekday.displayOrder, id: \.self) { day in
                let on = selection.contains(day)
                Button {
                    Haptics.tap()
                    if on { selection.remove(day) } else { selection.insert(day) }
                } label: {
                    Text(day.shortLabel)
                        .font(Theme.rounded(15, .heavy))
                        .frame(maxWidth: .infinity)
                        .frame(height: 40)
                        .background(on ? AnyShapeStyle(Theme.sunriseGradient) : AnyShapeStyle(Color.primary.opacity(0.07)),
                                    in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(on ? .white : .primary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(day.label)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// Grille de pastilles de couleur.
struct ColorSwatchPicker: View {
    let colors: [HexColor]
    @Binding var selection: HexColor

    var body: some View {
        HStack(spacing: 10) {
            ForEach(colors, id: \.self) { c in
                Circle()
                    .fill(Color(c))
                    .frame(width: 34, height: 34)
                    .overlay(Circle().stroke(Color.primary, lineWidth: selection == c ? 3 : 0).padding(-4))
                    .onTapGesture { Haptics.tap(); selection = c }
            }
        }
        .padding(.vertical, 4)
    }
}
