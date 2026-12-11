import SwiftUI
import DeboutCore

/// Écran bloquant quand la version installée n'est plus compatible avec le serveur.
/// La mise à jour passe exclusivement par l'App Store / TestFlight (aucun code téléchargé).
struct UpdateGateView: View {
    let minimum: AppVersion
    let url: URL?
    let message: String?

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            Image(systemName: "arrow.down.app.fill").font(.system(size: 64, weight: .bold)).foregroundStyle(Theme.sunriseGradient)
            Text("Mise à jour nécessaire").font(Theme.rounded(28, .heavy))
            Text(message ?? "Cette version de Debout (\(AppConfig.appVersion)) n'est plus compatible. Installe la version \(minimum) ou plus récente pour continuer à jouer avec tes amis. Tes réveils déjà programmés continuent de sonner.")
                .font(Theme.rounded(16, .medium)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if let url {
                Link(destination: url) { Text("Mettre à jour") }.buttonStyle(.chunky)
            } else {
                Text("Ouvre l'App Store (ou TestFlight) pour installer la dernière version.")
                    .font(Theme.rounded(14, .semibold)).multilineTextAlignment(.center)
            }
            Spacer()
        }
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.background)
    }
}

/// Bandeau discret quand une mise à jour est disponible.
struct UpdateBanner: View {
    let latest: AppVersion
    let url: URL?
    @State private var dismissed = false

    var body: some View {
        if !dismissed {
            HStack(spacing: 10) {
                Image(systemName: "sparkles").foregroundStyle(Theme.sunrise)
                Text("Debout \(latest.description) est disponible").font(Theme.rounded(14, .bold))
                Spacer()
                if let url { Link("Installer", destination: url).font(Theme.rounded(14, .heavy)) }
                Button { withAnimation { dismissed = true } } label: { Image(systemName: "xmark") }
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("Masquer")
            }
            .padding(12)
            .background(.regularMaterial, in: Capsule())
            .padding(.horizontal, 16)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
}

/// Message éphémère (succès, erreur non bloquante).
struct ToastView: View {
    let text: String
    var body: some View {
        Text(text)
            .font(Theme.rounded(14, .bold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(.regularMaterial, in: Capsule())
            .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
            .padding(.horizontal, 24)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .accessibilityAddTraits(.isStaticText)
    }
}
