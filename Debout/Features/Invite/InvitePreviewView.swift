import SwiftUI
import DeboutCore

/// Feuille affichée à l'ouverture d'un lien d'invitation (`https://<domaine>/invite/CODE`).
/// L'aperçu fonctionne sans compte ; rejoindre demande d'être connecté.
struct InvitePreviewView: View {
    let code: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var preview: InvitePreview?
    @State private var loadError: String?
    @State private var actionError: String?
    @State private var busy = false
    @State private var personalMission = MissionConfig.default
    @State private var showAuth = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if let preview {
                        content(preview)
                    } else if let loadError {
                        EmptyStateView(symbol: "wifi.exclamationmark", title: "Impossible de charger l'invitation", message: loadError)
                        Button("Réessayer") { Task { await load() } }.buttonStyle(.chunkySecondary)
                    } else {
                        ProgressView("Chargement de l'invitation…").padding(.top, 60)
                    }
                }
                .padding(20)
            }
            .background(Theme.background)
            .navigationTitle("Invitation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fermer") { dismiss() } }
            }
            .task { await load() }
            .sheet(isPresented: $showAuth) {
                NavigationStack { AuthView() }
            }
            .onChange(of: model.backend.isSignedIn) { _, signed in if signed { showAuth = false } }
        }
    }

    @ViewBuilder private func content(_ p: InvitePreview) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "alarm.waves.left.and.right.fill")
                .font(.system(size: 52, weight: .bold))
                .foregroundStyle(Theme.sunriseGradient)
                .symbolEffect(.bounce, value: preview?.code)
            Text("\(p.inviter ?? "Un ami") te défie !").font(Theme.rounded(26, .heavy)).multilineTextAlignment(.center)
            Text("Code \(InviteCode.formatted(code))").font(Theme.rounded(13, .bold)).foregroundStyle(.secondary)
        }
        .padding(.top, 8)

        if let comp = p.competition {
            Card {
                VStack(alignment: .leading, spacing: 10) {
                    Text(comp.title).font(Theme.rounded(20, .heavy))
                    Label(comp.mode.title, systemImage: comp.mode.symbol).font(Theme.rounded(14, .bold))
                    Text(comp.mode.subtitle).font(.footnote).foregroundStyle(.secondary)
                    Divider()
                    Label(scheduleText(comp), systemImage: "alarm").font(Theme.rounded(15, .semibold))
                    Label(comp.mode == .firstWins ? "Mission : la tienne (à choisir ci-dessous)" : "Mission : \(comp.mission.summary)",
                          systemImage: comp.mission.kind.symbol).font(Theme.rounded(15, .semibold))
                    Label("\(comp.players) joueur\(comp.players > 1 ? "s" : "") inscrit\(comp.players > 1 ? "s" : "")",
                          systemImage: "person.3.fill").font(Theme.rounded(15, .semibold))
                    if let exp = p.expiresAt {
                        Text("Lien valable jusqu'au \(exp.formatted(date: .abbreviated, time: .shortened))")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            if p.valid && comp.mode == .firstWins {
                Card {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Ta mission").font(Theme.rounded(17, .heavy))
                        MissionPicker(mission: $personalMission)
                    }
                }
            }
        }

        if !p.valid {
            ErrorBanner(message: p.reasonText)
            Button("Fermer") { model.declineInviteLink(); dismiss() }.buttonStyle(.chunkySecondary)
        } else if !model.backend.isConfigured {
            ErrorBanner(message: BackendError.notConfigured.localizedDescription)
        } else if !model.backend.isSignedIn {
            Text("Crée ton compte (30 secondes) pour rejoindre le défi. L'invitation reste en attente.")
                .font(Theme.rounded(14, .medium)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Créer un compte / Se connecter") { showAuth = true }.buttonStyle(.chunky)
        } else {
            if let actionError { ErrorBanner(message: actionError) }
            Button(busy ? "Inscription…" : "Rejoindre le défi") { Task { await join() } }
                .buttonStyle(.chunky)
                .disabled(busy || !personalMission.isReady)
            Button("Refuser", role: .destructive) { model.declineInviteLink(); dismiss() }
                .font(Theme.rounded(15, .bold))
        }
    }

    private func scheduleText(_ c: InvitePreview.Comp) -> String {
        let days = Weekday.summary(Set(c.weekdays.compactMap(Weekday.init(rawValue:))))
        var text = String(format: "%02d:%02d · %@", c.hour, c.minute, days)
        if c.timezone != TimeZone.current.identifier { text += " (heure de \(c.timezone))" }
        return text
    }

    private func load() async {
        loadError = nil
        do { preview = try await model.backend.invitePreview(code: code) }
        catch { loadError = error.localizedDescription }
    }

    private func join() async {
        busy = true
        defer { busy = false }
        actionError = nil
        do {
            try await model.redeemInvite(code: code, personalMission: personalMission)
            Haptics.success()
            model.toast = "Tu as rejoint « \(preview?.competition?.title ?? "le défi") » 🎉 Ton réveil est programmé."
            dismiss()
        } catch {
            Haptics.error()
            actionError = error.localizedDescription
        }
    }
}
