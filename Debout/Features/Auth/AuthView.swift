import SwiftUI
import DeboutCore

/// Connexion / inscription (Supabase Auth, e-mail + mot de passe).
struct AuthView: View {
    @Environment(AppModel.self) private var model
    @State private var isSignUp = true
    @State private var email = ""
    @State private var password = ""
    @State private var username = ""
    @State private var message: String?
    @State private var busy = false

    private var canSubmit: Bool {
        email.contains("@") && password.count >= 8 && (!isSignUp || Username.isValid(username))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                Image(systemName: "person.2.wave.2.fill").font(.system(size: 54, weight: .bold)).foregroundStyle(Theme.sunrise.gradient)
                    .padding(.top, 30)
                Text(isSignUp ? "Crée ton compte pour défier tes amis" : "Content de te revoir")
                    .font(Theme.rounded(24, .heavy)).multilineTextAlignment(.center)
                VStack(spacing: 12) {
                    if isSignUp {
                        field("Pseudo (3-20 caractères)", text: $username).textContentType(.username)
                    }
                    field("E-mail", text: $email).textContentType(.emailAddress).keyboardType(.emailAddress)
                    SecureField("Mot de passe (8 caractères min.)", text: $password)
                        .textContentType(isSignUp ? .newPassword : .password)
                        .padding(14)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
                }
                if let message { Text(message).font(Theme.rounded(14, .semibold)).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                Button(busy ? "…" : (isSignUp ? "Créer mon compte" : "Se connecter")) { Task { await submit() } }
                    .buttonStyle(.chunky)
                    .disabled(!canSubmit || busy)
                Button(isSignUp ? "J'ai déjà un compte" : "Créer un compte") { isSignUp.toggle(); message = nil }
                    .font(Theme.rounded(15, .bold))
            }
            .padding(24)
        }
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        TextField(title, text: text)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .padding(14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 14))
    }

    private func submit() async {
        busy = true
        defer { busy = false }
        do {
            if isSignUp {
                let signedIn = try await model.backend.signUp(email: email, password: password, username: username)
                if !signedIn { message = "Compte créé ! Confirme ton e-mail via le lien reçu, puis connecte-toi."
                    isSignUp = false }
            } else {
                try await model.backend.signIn(email: email, password: password)
            }
            if model.backend.isSignedIn {
                // Nouveau téléphone : on récupère l'avatar du serveur ; nouveau compte : on y envoie l'avatar local.
                if let avatar = model.backend.profile?.avatar, let room = model.backend.profile?.room {
                    model.store.avatar = avatar
                    model.store.room = room
                } else {
                    try? await model.backend.updateProfile(avatar: model.store.avatar, room: model.store.room)
                }
            }
        } catch {
            message = error.localizedDescription
        }
    }
}
