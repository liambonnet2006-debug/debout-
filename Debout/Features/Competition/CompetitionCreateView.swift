import SwiftUI
import DeboutCore

/// Création d'une compétition privée entre amis.
struct CompetitionCreateView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var prefill: WakeAlarm?
    var onCreated: () -> Void = {}

    @State private var title = "Défi du matin"
    @State private var mode: CompetitionMode = .firstWins
    @State private var time = Calendar.current.date(from: DateComponents(hour: 7, minute: 0)) ?? Date()
    @State private var weekdays: Set<Weekday> = Weekday.weekdays
    @State private var mission = MissionConfig(kind: .math, target: 3)
    @State private var invited: Set<UUID> = []
    @State private var assigned: [UUID: MissionKind] = [:]
    @State private var error: String?
    @State private var creating = false
    /// Défi créé : on enchaîne sur le partage du lien d'invitation.
    @State private var created: Competition?

    var body: some View {
        NavigationStack {
            Form {
                Section("Nom") { TextField("Nom du défi", text: $title) }
                Section("Mode") {
                    ForEach(CompetitionMode.allCases) { m in
                        Button { mode = m } label: {
                            HStack(spacing: 12) {
                                Image(systemName: m.symbol).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.sunrise).frame(width: 28)
                                VStack(alignment: .leading) {
                                    Text(m.title).font(Theme.rounded(16, .heavy))
                                    Text(m.subtitle).font(Theme.rounded(12, .medium)).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if mode == m { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.sunrise) }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                Section("Heure du réveil commun") {
                    DatePicker("Heure", selection: $time, displayedComponents: .hourAndMinute)
                    WeekdayPicker(selection: $weekdays)
                }
                Section {
                    MissionPicker(mission: $mission)
                } header: {
                    Text(mode == .firstWins ? "Ta mission (chacun choisit la sienne)" : "Mission de la compétition")
                } footer: {
                    if mission.kind.needsReference {
                        Text("Chaque joueur utilisera sa propre référence (photo/QR) ; sans référence, une mission de secours vérifiable est proposée.")
                    }
                }
                Section {
                    if model.backend.friends.isEmpty {
                        Text("Pas encore d'amis dans Debout ? Pas de souci : un lien d'invitation à envoyer sera créé juste après.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(model.backend.friends) { friend in
                        VStack(alignment: .leading, spacing: 8) {
                            Button {
                                if invited.contains(friend.id) { invited.remove(friend.id) } else { invited.insert(friend.id) }
                            } label: {
                                HStack {
                                    AvatarBadge(avatar: friend.displayAvatar, size: 34)
                                    Text(friend.username).font(Theme.rounded(16, .bold))
                                    Spacer()
                                    Image(systemName: invited.contains(friend.id) ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(Theme.sunrise)
                                }
                            }
                            .buttonStyle(.plain)
                            if mode == .custom, invited.contains(friend.id) {
                                Picker("Mission de \(friend.username)", selection: Binding(
                                    get: { assigned[friend.id] ?? .pushups }, set: { assigned[friend.id] = $0 })) {
                                    ForEach(MissionKind.allCases.filter { !$0.needsReference }) { Text($0.title).tag($0) }
                                }
                                .font(Theme.rounded(13, .semibold))
                            }
                        }
                    }
                } header: {
                    Text("Inviter des amis")
                } footer: {
                    Text("Après la création, tu obtiens un lien à envoyer sur WhatsApp, Instagram, Snapchat, Messenger ou iMessage.")
                }
                if let error { Section { ErrorBanner(message: error) } }
            }
            .navigationTitle("Nouveau défi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(creating ? "…" : "Créer") { Task { await create() } }
                        .bold()
                        .disabled(creating || title.trimmingCharacters(in: .whitespaces).isEmpty || !mission.isReady)
                }
            }
            .sheet(item: $created, onDismiss: { dismiss(); onCreated() }) { competition in
                ShareInviteView(competition: competition, autoCreate: true)
            }
            .onAppear {
                if let a = prefill {
                    time = Calendar.current.date(from: DateComponents(hour: a.hour, minute: a.minute)) ?? time
                    weekdays = a.weekdays
                    mission = a.mission
                    title = a.label == "Réveil" ? title : a.label
                }
            }
        }
    }

    private func create() async {
        creating = true
        defer { creating = false }
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        // Les missions assignées n'emportent pas de référence (elle est propre à chaque téléphone).
        var shared = mission
        shared.referenceID = nil
        var assignedMissions: [UUID: MissionConfig] = [:]
        if mode == .custom {
            for id in invited { assignedMissions[id] = MissionConfig(kind: assigned[id] ?? .pushups) }
        }
        do {
            let id = try await model.backend.createCompetition(
                title: title.trimmingCharacters(in: .whitespaces), mode: mode, hour: c.hour ?? 7, minute: c.minute ?? 0,
                weekdays: weekdays, mission: shared, invitees: Array(invited), assigned: assignedMissions)
            if let competition = model.backend.competitions.first(where: { $0.id == id }) {
                await model.ensureAlarm(for: competition, mission: mission)
            }
            if let prefill { await model.delete(prefill) }
            Haptics.success()
            if let competition = model.backend.competitions.first(where: { $0.id == id }), AppConfig.inviteHost != nil {
                created = competition
            } else {
                dismiss()
                onCreated()
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}
