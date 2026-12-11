import SwiftUI
import FamilyControls
import DeboutCore

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var showAppPicker = false
    @State private var username = ""
    @State private var usernameMessage: String?
    @State private var confirmDelete = false
    @State private var deleting = false
    @State private var deleteError: String?

    var body: some View {
        @Bindable var store = model.store
        Form {
            Section {
                Label(model.alarmService.reliability.title,
                      systemImage: model.alarmService.reliability == .systemAlarm ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                    .foregroundStyle(model.alarmService.reliability == .systemAlarm ? Theme.success : Theme.danger)
                Text(model.alarmService.reliability.explanation).font(.footnote).foregroundStyle(.secondary)
                if model.alarmService.reliability != .systemAlarm {
                    Button("Autoriser les alarmes") {
                        Task { await model.alarmService.requestAuthorization(); await model.resync() }
                    }
                    Button("Ouvrir les Réglages iOS") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                }
            } header: { Text("Fiabilité du réveil") }

            if AppConfig.isScreenTimeAvailable {
                Section {
                    if model.appLock.isAuthorized {
                        Button { showAppPicker = true } label: { LabeledContent("Apps à verrouiller", value: model.appLock.selectionSummary) }
                        Stepper("Déblocage auto après \(store.settings.appLockMaxMinutes) min",
                                value: $store.settings.appLockMaxMinutes, in: 15...240, step: 15)
                        if model.appLock.isLocked {
                            Text("Verrouillage actif en ce moment.").foregroundStyle(Theme.danger)
                        }
                    } else {
                        Button("Activer Screen Time") { Task { await model.appLock.requestAuthorization() } }
                    }
                    if let e = model.appLock.lastError { Text(e).font(.footnote).foregroundStyle(Theme.danger) }
                } header: { Text("Verrouillage d'apps") } footer: {
                    Text("Debout ne voit jamais quelles apps tu choisis : iOS ne lui transmet que des jetons anonymes.")
                }
            }

            Section {
                VStack(alignment: .leading) {
                    Text("Exigence de ressemblance photo : \(Int((1 - store.settings.photoMatchThreshold) * 100))")
                    Slider(value: $store.settings.photoMatchThreshold, in: 0.3...0.9)
                }
            } header: { Text("Missions photo") } footer: {
                Text("Vers la droite : plus tolérant. Teste ta mission photo depuis l'éditeur de réveil pour régler ce curseur.")
            }

            Section("Compte") {
                if !model.backend.isConfigured {
                    Text("Serveur non configuré : mode solo uniquement.").foregroundStyle(.secondary)
                } else if model.backend.isSignedIn {
                    HStack {
                        TextField("Pseudo", text: $username).textInputAutocapitalization(.never).autocorrectionDisabled()
                        Button("Renommer") {
                            Task {
                                do { try await model.backend.updateProfile(username: username); usernameMessage = "Pseudo mis à jour." }
                                catch { usernameMessage = error.localizedDescription }
                            }
                        }
                        .disabled(!Username.isValid(username) || username == model.backend.profile?.username)
                    }
                    if let usernameMessage { Text(usernameMessage).font(.footnote).foregroundStyle(.secondary) }
                    Button("Se déconnecter", role: .destructive) { Task { await model.backend.signOut() } }
                    Button(deleting ? "Suppression…" : "Supprimer mon compte", role: .destructive) { confirmDelete = true }
                        .disabled(deleting)
                    if let deleteError { Text(deleteError).font(.footnote).foregroundStyle(Theme.danger) }
                } else {
                    NavigationLink("Se connecter") { AuthView() }
                }
            }

            Section("Application") {
                LabeledContent("Version", value: "\(AppConfig.appVersion) (\(AppConfig.buildNumber))")
                if case .recommended(let latest) = model.updatePolicy, let url = model.updateURL {
                    Link("Installer la version \(latest.description)", destination: url)
                }
                if let url = AppConfig.privacyPolicyURL {
                    Link("Politique de confidentialité", destination: url)
                }
            }

            Section("À savoir") {
                Text("• Le bouton « Arrêter » de l'alarme système ne peut pas être supprimé par une app : la compétition se gagne en validant la mission dans Debout.\n• Les missions ne sont validées que par les capteurs (podomètre, proximité, caméra, QR, calculs).\n• Le classement et l'heure de victoire sont calculés par le serveur.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Paramètres")
        .onAppear { username = model.backend.profile?.username ?? "" }
        .familyActivityPicker(isPresented: $showAppPicker, selection: Binding(
            get: { model.appLock.selection },
            set: { model.appLock.selection = $0; model.appLock.sync(model.store.alarms, maxMinutes: model.store.settings.appLockMaxMinutes) }))
        .confirmationDialog("Supprimer définitivement ton compte ?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Supprimer mon compte et mes données", role: .destructive) {
                Task {
                    deleting = true
                    defer { deleting = false }
                    do {
                        try await model.deleteAccount()
                        model.toast = "Compte supprimé. Tes réveils solo restent sur ce téléphone."
                    } catch { deleteError = error.localizedDescription }
                }
            }
        } message: {
            Text("Ton profil, tes amis, tes défis, tes résultats et ton XP seront effacés du serveur. Les défis que tu as créés seront annulés. Cette action est irréversible.")
        }
        .onChange(of: store.settings.appLockMaxMinutes) { _, _ in
            model.appLock.sync(model.store.alarms, maxMinutes: model.store.settings.appLockMaxMinutes)
        }
    }
}
