import SwiftUI
import DeboutCore

/// Création et gestion des liens d'invitation d'une compétition.
/// Le lien s'envoie partout (WhatsApp, Instagram, Snapchat, Messenger, iMessage)
/// via la feuille de partage iOS.
struct ShareInviteView: View {
    let competition: Competition
    /// Vrai juste après la création d'un défi : un premier lien est généré automatiquement.
    var autoCreate = false
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var invitations: [Invitation] = []
    @State private var expiresHours = 72
    @State private var maxUses = 10
    @State private var busy = false
    @State private var error: String?
    @State private var copied: String?

    private var host: String? { AppConfig.inviteHost }

    var body: some View {
        NavigationStack {
            Form {
                if host == nil {
                    Section {
                        ErrorBanner(message: "Aucun domaine d'invitation configuré (INVITE_DOMAIN dans Config/Secrets.xcconfig). Les liens ne peuvent pas être générés.")
                    }
                }
                Section {
                    Picker("Validité", selection: $expiresHours) {
                        Text("24 heures").tag(24)
                        Text("3 jours").tag(72)
                        Text("7 jours").tag(168)
                        Text("30 jours").tag(720)
                    }
                    Stepper("Utilisations max : \(maxUses)", value: $maxUses, in: 1...50)
                    Button {
                        Task { await create() }
                    } label: {
                        Label(busy ? "Création…" : "Créer un lien d'invitation", systemImage: "link.badge.plus")
                    }
                    .disabled(busy || host == nil)
                } header: {
                    Text("Nouveau lien")
                } footer: {
                    Text("Chaque personne ne peut utiliser un lien qu'une fois. Tu peux le désactiver à tout moment.")
                }

                if let error { Section { ErrorBanner(message: error) } }

                Section("Liens") {
                    if invitations.isEmpty {
                        Text("Aucun lien pour l'instant.").foregroundStyle(.secondary)
                    }
                    ForEach(invitations) { inv in row(inv) }
                }
            }
            .navigationTitle("Inviter par lien")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
            .task {
                await reload()
                if autoCreate, host != nil, !invitations.contains(where: \.isUsable) { await create() }
            }
            .refreshable { await reload() }
        }
    }

    @ViewBuilder private func row(_ inv: Invitation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(InviteCode.formatted(inv.code)).font(.system(.body, design: .monospaced).weight(.bold))
                Spacer()
                Text(inv.statusText).font(.caption).foregroundStyle(inv.isUsable ? Color.secondary : Theme.danger)
            }
            if inv.isUsable, let host, let url = inv.url(host: host) {
                HStack {
                    ShareLink(item: url, subject: Text("Défi Debout"), message: Text(shareMessage)) {
                        Label("Partager", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.borderedProminent)
                    Button {
                        UIPasteboard.general.url = url
                        copied = inv.code
                        Haptics.tap()
                    } label: {
                        Label(copied == inv.code ? "Copié" : "Copier", systemImage: copied == inv.code ? "checkmark" : "doc.on.doc")
                    }
                    .buttonStyle(.bordered)
                }
            }
        }
        .padding(.vertical, 4)
        .swipeActions {
            if inv.isUsable {
                Button("Désactiver", role: .destructive) { Task { await revoke(inv) } }
            }
        }
    }

    private var shareMessage: String {
        "⏰ Je te défie au réveil sur Debout : « \(competition.title) » à \(competition.timeString). Le premier debout gagne !"
    }

    private func reload() async {
        do { invitations = try await model.backend.invitations(for: competition.id) }
        catch { self.error = error.localizedDescription }
    }

    private func create() async {
        busy = true
        defer { busy = false }
        error = nil
        do {
            let inv = try await model.backend.createInvitation(for: competition.id, expiresHours: expiresHours, maxUses: maxUses)
            withAnimation { invitations.insert(inv, at: 0) }
            Haptics.success()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func revoke(_ inv: Invitation) async {
        do {
            try await model.backend.revokeInvitation(inv.code)
            await reload()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Champ « coller un lien ou un code » : utilise PasteButton (pas d'alerte
/// d'autorisation du presse-papiers) et accepte aussi la saisie manuelle.
struct PasteCodeField: View {
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Lien ou code d'invitation", text: $text)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .onSubmit(submit)
                PasteButton(payloadType: String.self) { strings in
                    guard let first = strings.first else { return }
                    Task { @MainActor in text = first; submit() }
                }
                .labelStyle(.iconOnly)
                .buttonBorderShape(.capsule)
            }
            if let error { Text(error).font(.footnote).foregroundStyle(Theme.danger) }
        }
    }

    private func submit() {
        guard let link = PastedCode.interpret(text, allowedHosts: AppConfig.allowedLinkHosts) else {
            error = "Ce n'est ni un lien Debout, ni un code valide."
            return
        }
        error = nil
        text = ""
        model.open(link)
    }
}
