import SwiftUI
import DeboutCore

/// Écran de mission : personnage 3D animé + validateur réel de la mission.
struct MissionRunnerView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Bindable var session: WakeSession
    @State private var progress: MissionProgress
    @State private var pulse = 0
    @State private var confirmAbandon = false
    @State private var completing = false

    init(session: WakeSession) {
        self.session = session
        _progress = State(initialValue: MissionProgress(mission: session.mission))
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            RoomSceneView(room: model.store.room,
                          players: [ScenePlayer(id: model.backend.userID ?? UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
                                                name: "Moi", avatar: model.store.avatar,
                                                state: .exercising(progress.mission.kind), pulse: pulse)],
                          background: Color(hex: "#FFE0C2"), interactive: false)
                .frame(height: 210)
                .overlay(alignment: .bottomTrailing) { counter.padding(12) }

            ScrollView {
                VStack(spacing: 16) {
                    if let warning = session.warning { ErrorBanner(message: warning) }
                    missionContent
                    Text(progress.mission.kind.validationDescription)
                        .font(Theme.rounded(12, .medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(20)
            }
        }
        .background(Theme.background)
        .interactiveDismissDisabled()
        .onAppear {
            substituteIfReferenceMissing()
            model.missionDidStart(session)
        }
        .onChange(of: progress) { old, new in
            if new.current > old.current { pulse += 1 }
            model.reportProgress(new, in: session)
            if new.isValidated, !completing {
                completing = true
                Task { await model.complete(new, in: session) }
            }
        }
        .confirmationDialog("Abandonner la mission ?", isPresented: $confirmAbandon, titleVisibility: .visible) {
            Button(session.isPractice ? "Quitter" : "Abandonner (réveil raté)", role: .destructive) {
                model.abandon(session)
                dismiss()
            }
        } message: {
            Text(session.isPractice ? "C'est un entraînement, rien n'est enregistré." :
                 "Ce réveil comptera comme raté et ta série sera remise à zéro.")
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(session.isPractice ? "Entraînement" : (session.competitionTitle ?? "Mission du réveil"))
                    .font(Theme.rounded(13, .bold)).foregroundStyle(.secondary)
                Label(progress.mission.kind.title, systemImage: progress.mission.kind.symbol)
                    .font(Theme.rounded(22, .heavy))
            }
            Spacer()
            if session.roundID != nil {
                Button { session.phase = .live } label: {
                    Image(systemName: "list.number").font(.system(size: 18, weight: .bold))
                        .padding(10).background(Theme.card, in: Circle())
                }
                .accessibilityLabel("Voir le classement")
            }
            Button { confirmAbandon = true } label: {
                Image(systemName: "xmark").font(.system(size: 16, weight: .bold))
                    .padding(10).background(Theme.card, in: Circle())
            }
            .accessibilityLabel("Abandonner")
        }
        .foregroundStyle(.primary)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
    }

    private var counter: some View {
        ZStack {
            ProgressRing(progress: progress.fraction, lineWidth: 8)
            VStack(spacing: 0) {
                Text("\(progress.current)").font(Theme.rounded(22, .heavy)).contentTransition(.numericText())
                Text("/ \(progress.target)").font(Theme.rounded(11, .bold)).foregroundStyle(.secondary)
            }
        }
        .frame(width: 76, height: 76)
        .padding(6)
        .background(.ultraThinMaterial, in: Circle())
    }

    @ViewBuilder private var missionContent: some View {
        switch progress.mission.kind {
        case .math: MathMissionView(progress: $progress)
        case .shake: ShakeMissionView(progress: $progress)
        case .steps: StepsMissionView(progress: $progress)
        case .pushups: PushupsMissionView(progress: $progress)
        case .squats: SquatsMissionView(progress: $progress)
        case .bedPhoto, .objectPhoto:
            PhotoMatchMissionView(progress: $progress, reference: model.references.resolve(for: progress.mission),
                                  threshold: model.store.settings.photoMatchThreshold)
        case .qrCode: QRMissionView(progress: $progress, reference: model.references.resolve(for: progress.mission))
        case .barcode: QRMissionView(progress: $progress, reference: model.references.resolve(for: progress.mission), isBarcode: true)
        case .memory: MemoryMissionView(progress: $progress)
        }
    }

    /// Mission à référence sans référence sur ce téléphone (ex. imposée par un ami) :
    /// on bascule, de façon visible, sur une mission de secours vérifiable.
    private func substituteIfReferenceMissing() {
        let m = progress.mission
        guard m.kind.needsReference, model.references.resolve(for: m) == nil else { return }
        let fallback = MissionConfig(kind: .math, target: 5, difficulty: .hard)
        session.mission = fallback
        progress = MissionProgress(mission: fallback)
        session.warning = "Aucune référence « \(m.kind.title) » n'est configurée sur ce téléphone. Mission de secours : 5 calculs difficiles."
    }
}
