import SwiftUI
import AVFoundation
import FamilyControls
import DeboutCore

struct AlarmEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var alarm: WakeAlarm
    let isNew: Bool
    @State private var time = Date()
    @State private var player: AVAudioPlayer?
    @State private var showAppPicker = false
    @State private var showCompetition = false
    @State private var confirmDelete = false
    @State private var practice: WakeSession?

    private var competition: Competition? {
        alarm.competitionID.flatMap { id in model.backend.competitions.first { $0.id == id } }
    }
    /// Une compétition impose l'heure et les jours ; la mission n'est libre qu'en First Wins.
    private var missionEditable: Bool { competition == nil || competition?.mode == .firstWins }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Heure", selection: $time, displayedComponents: .hourAndMinute)
                        .datePickerStyle(.wheel)
                        .labelsHidden()
                        .frame(maxWidth: .infinity)
                        .disabled(alarm.competitionID != nil)
                    TextField("Nom du réveil", text: $alarm.label)
                }
                Section("Répétition") {
                    WeekdayPicker(selection: $alarm.weekdays)
                        .disabled(alarm.competitionID != nil)
                    Text(Weekday.summary(alarm.weekdays)).font(.footnote).foregroundStyle(.secondary)
                }
                Section("Sonnerie") {
                    Picker("Son", selection: $alarm.sound) {
                        ForEach(AlarmSound.allCases) { Text($0.title).tag($0) }
                    }
                    .onChange(of: alarm.sound) { _, s in preview(s) }
                }
                Section {
                    if missionEditable {
                        MissionPicker(mission: $alarm.mission)
                    } else {
                        LabeledContent("Mission imposée", value: competition?.mission.summary ?? alarm.mission.summary)
                    }
                    Button {
                        practice = model.practice(alarm.mission)
                    } label: { Label("Tester la mission maintenant", systemImage: "play.circle.fill") }
                        .disabled(!alarm.mission.isReady)
                } header: { Text("Mission") } footer: {
                    if !alarm.mission.isReady { Text("Configure une référence pour cette mission avant d'enregistrer.") }
                }
                if AppConfig.isScreenTimeAvailable { appLockSection }
                competitionSection
                if !isNew {
                    Section {
                        Button("Supprimer le réveil", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .navigationTitle(isNew ? "Nouveau réveil" : "Modifier")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { save() }.bold().disabled(!alarm.mission.isReady)
                }
            }
            .onAppear {
                time = Calendar.current.date(from: DateComponents(hour: alarm.hour, minute: alarm.minute)) ?? Date()
                if isNew, model.alarmService.reliability == .none {
                    Task { await model.alarmService.requestAuthorization() }
                }
            }
            .familyActivityPicker(isPresented: $showAppPicker, selection: Binding(
                get: { model.appLock.selection }, set: { model.appLock.selection = $0 }))
            .fullScreenCover(item: $practice) { session in
                WakeSessionView(session: session)
            }
            .sheet(isPresented: $showCompetition) {
                CompetitionCreateView(prefill: alarm) { dismiss() }
            }
            .confirmationDialog("Supprimer ce réveil ?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Supprimer", role: .destructive) {
                    Task { await model.delete(alarm); dismiss() }
                }
            }
        }
    }

    @ViewBuilder private var appLockSection: some View {
        Section {
            Toggle("Verrouiller des apps jusqu'à la mission", isOn: $alarm.locksApps)
                .disabled(!model.appLock.isAuthorized)
            if model.appLock.isAuthorized {
                Button { showAppPicker = true } label: {
                    LabeledContent("Apps verrouillées", value: model.appLock.selectionSummary)
                }
            } else {
                Button("Activer Screen Time") { Task { await model.appLock.requestAuthorization() } }
            }
            if let e = model.appLock.lastError { Text(e).font(.footnote).foregroundStyle(Theme.danger) }
        } header: { Text("Réseaux sociaux") } footer: {
            Text("Utilise Screen Time d'Apple : les apps choisies (Instagram, TikTok, YouTube…) affichent un écran de blocage dès la sonnerie, jusqu'à la validation de ta mission (déblocage automatique après \(model.store.settings.appLockMaxMinutes) min).")
        }
    }

    @ViewBuilder private var competitionSection: some View {
        Section("Défi entre amis") {
            if let competition {
                LabeledContent("Compétition", value: competition.title)
                LabeledContent("Mode", value: competition.mode.title)
                ForEach(competition.members ?? []) { m in
                    HStack {
                        Text(m.profile?.username ?? "?")
                        Spacer()
                        Text(m.status == .accepted ? "A rejoint" : m.status == .invited ? "Invité" : "A refusé")
                            .foregroundStyle(m.status == .accepted ? Theme.success : .secondary)
                    }
                }
            } else if alarm.competitionID != nil {
                Text("Compétition introuvable (hors ligne ?)").foregroundStyle(.secondary)
            } else {
                Button { showCompetition = true } label: {
                    Label("Inviter des amis sur ce réveil", systemImage: "person.badge.plus")
                }
                .disabled(!model.backend.isSignedIn)
                if !model.backend.isSignedIn {
                    Text("Connecte-toi (onglet Amis) pour défier tes amis.").font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func save() {
        let c = Calendar.current.dateComponents([.hour, .minute], from: time)
        alarm.hour = c.hour ?? alarm.hour
        alarm.minute = c.minute ?? alarm.minute
        if alarm.label.trimmingCharacters(in: .whitespaces).isEmpty { alarm.label = "Réveil" }
        player?.stop()
        Task {
            await model.save(alarm)
            dismiss()
        }
    }

    private func preview(_ sound: AlarmSound) {
        player?.stop()
        guard let name = sound.fileName, let url = Bundle.main.url(forResource: name, withExtension: nil) else { return }
        player = try? AVAudioPlayer(contentsOf: url)
        player?.play()
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [player] in player?.stop() }
    }
}

// MARK: - Choix de mission

struct MissionPicker: View {
    @Binding var mission: MissionConfig
    @Environment(AppModel.self) private var model
    @State private var capturingReference = false
    @State private var scanningBarcode = false
    @State private var showingQR: MissionReference?

    var body: some View {
        ForEach(MissionCategory.allCases) { category in
            VStack(alignment: .leading, spacing: 8) {
                Text(category.title.uppercased()).font(Theme.rounded(11, .heavy)).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 10)], spacing: 10) {
                    ForEach(category.kinds) { kind in tile(kind) }
                }
            }
            .padding(.vertical, 4)
        }
        .sheet(item: $showingQR) { ref in QRCodeSheet(reference: ref) }
        .sheet(isPresented: $capturingReference) {
            ReferenceCaptureView(kind: mission.kind) { ref in mission.referenceID = ref.id }
        }
        .sheet(isPresented: $scanningBarcode) {
            BarcodeCaptureView { ref in mission.referenceID = ref.id }
        }

        if mission.kind.targetOptions.count > 1 {
            Picker("Objectif", selection: $mission.target) {
                ForEach(mission.kind.targetOptions, id: \.self) { Text("\($0) \(mission.kind.unit)").tag($0) }
            }
            .pickerStyle(.segmented)
        }
        if mission.kind == .math || mission.kind == .memory {
            Picker("Difficulté", selection: $mission.difficulty) {
                ForEach(MathDifficulty.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        }
        reliabilityNote
        if mission.kind.needsReference { referenceRows }
    }

    private func tile(_ kind: MissionKind) -> some View {
        let selected = mission.kind == kind
        return Button {
            Haptics.tap()
            withAnimation(.snappy) {
                mission = MissionConfig(kind: kind, difficulty: mission.difficulty,
                                        referenceID: model.references.references(for: kind).last?.id)
            }
        } label: {
            VStack(spacing: 6) {
                Image(systemName: kind.symbol).font(.system(size: 22, weight: .bold))
                Text(kind.title).font(Theme.rounded(11, .bold)).multilineTextAlignment(.center).lineLimit(2)
            }
            .frame(maxWidth: .infinity, minHeight: 74)
            .background(selected ? AnyShapeStyle(Theme.sunriseGradient) : AnyShapeStyle(Color.primary.opacity(0.06)),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .foregroundStyle(selected ? .white : .primary)
            .overlay(alignment: .topTrailing) {
                if kind.reliability == .weak {
                    Image(systemName: "exclamationmark.circle.fill").font(.system(size: 12))
                        .foregroundStyle(selected ? .white : Theme.amber).padding(6)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(kind.title), \(kind.reliability.title)")
    }

    /// Fiabilité affichée honnêtement : aucune mission n'est présentée comme infaillible.
    private var reliabilityNote: some View {
        let r = mission.kind.reliability
        return VStack(alignment: .leading, spacing: 4) {
            Label(r.title, systemImage: r == .strong ? "checkmark.shield.fill" : (r == .medium ? "shield.lefthalf.filled" : "exclamationmark.triangle.fill"))
                .font(Theme.rounded(13, .bold))
                .foregroundStyle(r == .strong ? Theme.success : (r == .medium ? Theme.sunrise : Theme.amber))
            Text(mission.kind.validationDescription).font(.footnote).foregroundStyle(.secondary)
            if let limit = mission.kind.knownLimitation {
                Text("Limite : \(limit)").font(.footnote).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var referenceRows: some View {
        let refs = model.references.references(for: mission.kind)
        ForEach(refs) { ref in
            HStack {
                Image(systemName: mission.referenceID == ref.id ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(Theme.sunrise)
                if let img = model.references.image(for: ref) {
                    Image(uiImage: img).resizable().scaledToFill().frame(width: 40, height: 40).clipShape(RoundedRectangle(cornerRadius: 8))
                }
                Text(ref.name)
                Spacer()
                if ref.kind == .qr {
                    Button("Afficher") { showingQR = ref }.buttonStyle(.borderless)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { mission.referenceID = ref.id }
            .swipeActions { Button("Supprimer", role: .destructive) { model.references.delete(ref) } }
        }
        switch mission.kind {
        case .qrCode:
            Button {
                let ref = model.references.addQRCode(name: "QR \(refs.count + 1)")
                mission.referenceID = ref.id
                showingQR = ref
            } label: { Label("Créer un QR code à imprimer", systemImage: "qrcode") }
        case .barcode:
            Button { scanningBarcode = true } label: {
                Label("Scanner un produit de référence", systemImage: "barcode.viewfinder")
            }
        default:
            Button { capturingReference = true } label: {
                Label(mission.kind == .bedPhoto ? "Photographier mon lit fait" : "Photographier l'objet de référence",
                      systemImage: "camera.fill")
            }
        }
    }
}

/// Enregistre le code-barres d'un produit gardé dans une autre pièce.
struct BarcodeCaptureView: View {
    let onSaved: (MissionReference) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var camera = CameraController()
    @State private var scanned: String?
    @State private var name = ""
    @State private var error: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                CameraPreview(session: camera.session)
                    .frame(height: 320)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12).stroke(.white.opacity(0.9), lineWidth: 3).frame(width: 260, height: 120)
                    }
                if let scanned {
                    Label("Code lu : \(scanned)", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.success)
                        .font(Theme.rounded(14, .bold))
                    TextField("Nom du produit (ex. « Dentifrice »)", text: $name).textFieldStyle(.roundedBorder)
                    Button("Enregistrer") {
                        let title = name.trimmingCharacters(in: .whitespaces)
                        onSaved(app.references.addBarcode(scanned, name: title.isEmpty ? "Produit" : title))
                        dismiss()
                    }
                    .buttonStyle(.chunky)
                } else {
                    Text("Choisis un produit qui reste dans une autre pièce (cuisine, salle de bain) et scanne son code-barres.")
                        .font(Theme.rounded(14, .semibold)).multilineTextAlignment(.center)
                }
                if let error { ErrorBanner(message: error) }
            }
            .padding(20)
            .navigationTitle("Code-barres de référence")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } } }
            .task {
                guard await CameraController.requestAccess() else { error = "Accès caméra refusé (Réglages > Debout)."; return }
                do { try camera.configure(mode: .barcode, position: .back) } catch { self.error = error.localizedDescription; return }
                camera.onQRCode = { value in
                    guard scanned == nil else { return }
                    Haptics.success()
                    scanned = value
                    camera.stop()
                }
                camera.start()
            }
            .onDisappear { camera.stop() }
        }
    }
}

/// Prise de la photo de référence (lit fait, objet).
struct ReferenceCaptureView: View {
    let kind: MissionKind
    let onSaved: (MissionReference) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var model = PhotoSessionModel()
    @State private var name = ""
    @State private var captured: UIImage?

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                Group {
                    if let captured {
                        Image(uiImage: captured).resizable().scaledToFill()
                    } else {
                        CameraPreview(session: model.camera.session)
                    }
                }
                .frame(height: 420)
                .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                Text(kind == .bedPhoto ? "Fais ton lit, puis photographie-le depuis un endroit facile à retrouver (ex. la porte)."
                                       : "Photographie un objet situé dans une autre pièce (cafetière, brosse à dents…).")
                    .font(Theme.rounded(14, .semibold)).multilineTextAlignment(.center)
                TextField("Nom (ex. « Mon lit », « Cafetière »)", text: $name).textFieldStyle(.roundedBorder)
                if let e = model.error { ErrorBanner(message: e) }
                if captured == nil {
                    Button("Prendre la photo") {
                        Task { captured = try? await model.camera.capturePhoto(); model.camera.stop() }
                    }.buttonStyle(.chunky)
                } else {
                    HStack {
                        Button("Reprendre") { captured = nil; model.camera.start() }.buttonStyle(.chunkySecondary)
                        Button("Enregistrer") { save() }.buttonStyle(.chunky)
                    }
                }
            }
            .padding(20)
            .navigationTitle("Photo de référence")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Annuler") { dismiss() } } }
            .task { await model.start() }
            .onDisappear { model.camera.stop() }
        }
    }

    private func save() {
        guard let captured else { return }
        let title = name.trimmingCharacters(in: .whitespaces).isEmpty ? kind.title : name
        if let ref = try? app.references.addPhoto(captured, missionKind: kind, name: title) {
            onSaved(ref)
            dismiss()
        }
    }
}

/// Affiche le QR code à imprimer / enregistrer.
struct QRCodeSheet: View {
    let reference: MissionReference
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                if let img = reference.payload.flatMap({ QRCodeGenerator.image(for: $0) }) {
                    Image(uiImage: img).interpolation(.none).resizable().scaledToFit()
                        .frame(maxWidth: 280).padding(20).background(.white, in: RoundedRectangle(cornerRadius: 20))
                    ShareLink(item: Image(uiImage: img), preview: SharePreview(reference.name, image: Image(uiImage: img))) {
                        Label("Imprimer / enregistrer", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.chunky)
                }
                Text("Imprime ce code et colle-le dans une autre pièce (cuisine, salle de bain). Le matin, il faudra aller le scanner.")
                    .font(Theme.rounded(14, .medium)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            .padding(24)
            .navigationTitle(reference.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
        }
    }
}
