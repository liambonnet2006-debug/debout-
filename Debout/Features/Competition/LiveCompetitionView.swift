import SwiftUI
import DeboutCore

@MainActor
@Observable
final class LiveRoundModel {
    var round: Round?
    var error: String?
    private var pulses: [UUID: Int] = [:]
    private var lastProgress: [UUID: Double] = [:]

    var participants: [ParticipantResult] {
        CompetitionRules.liveRanking((round?.results ?? []).map(\.asParticipant))
    }

    func avatar(for id: UUID) -> AvatarConfig {
        round?.results?.first { $0.userID == id }?.profile?.avatar ?? .seeded(id)
    }

    func pulse(for id: UUID) -> Int { pulses[id] ?? 0 }

    func reload(_ backend: BackendService, roundID: UUID) async {
        do {
            let r = try await backend.round(roundID)
            for res in r.results ?? [] {
                if let old = lastProgress[res.userID], res.progress > old { pulses[res.userID, default: 0] += 1 }
                lastProgress[res.userID] = res.progress
            }
            round = r
            if let alarmAt = round?.alarmAt, round?.closedAt == nil,
               CompetitionRules.isRoundOver(participants, alarmAt: alarmAt, now: Date()) {
                await backend.closeRound(roundID)
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

/// Écran de compétition en direct : dortoir 3D partagé + classement temps réel.
struct LiveCompetitionView: View {
    @Environment(AppModel.self) private var model
    @Bindable var session: WakeSession
    @State private var live = LiveRoundModel()
    @State private var now = Date()

    private let ticker = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(spacing: 0) {
            header
            RoomSceneView(room: model.store.room, players: scenePlayers, background: Color(hex: "#FFD8B8"))
                .frame(height: 300)
            ScrollView {
                VStack(spacing: 12) {
                    if let w = session.warning { ErrorBanner(message: w) }
                    if session.roundID == nil && session.warning == nil {
                        ProgressView("Connexion à la manche…").padding()
                    }
                    ForEach(Array(live.participants.enumerated()), id: \.element.id) { index, p in
                        ParticipantRow(position: index + 1, participant: p, avatar: live.avatar(for: p.userID),
                                       isMe: p.userID == model.backend.userID, alarmAt: session.fireDate)
                    }
                }
                .padding(20)
            }
            Button {
                session.phase = .mission
            } label: {
                Label(myResult?.status == .completed ? "Mission terminée" : "Commencer ma mission",
                      systemImage: session.mission.kind.symbol)
            }
            .buttonStyle(.chunky)
            .disabled(myResult?.status == .completed)
            .padding(20)
        }
        .background(Theme.background)
        .task(id: session.roundID) {
            guard let roundID = session.roundID else { return }
            await live.reload(model.backend, roundID: roundID)
            // Temps réel + filet de sécurité par sondage toutes les 5 s.
            await withTaskGroup(of: Void.self) { group in
                group.addTask { @MainActor in
                    for await _ in model.backend.roundChanges(roundID) { await live.reload(model.backend, roundID: roundID) }
                }
                group.addTask { @MainActor in
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(5))
                        await live.reload(model.backend, roundID: roundID)
                    }
                }
            }
        }
        .onReceive(ticker) { now = $0 }
    }

    private var myResult: ParticipantResult? {
        live.participants.first { $0.userID == model.backend.userID }
    }

    private var header: some View {
        VStack(spacing: 4) {
            Text(session.competitionTitle ?? "Compétition").font(Theme.rounded(14, .bold)).foregroundStyle(.secondary)
            Text(elapsed).font(Theme.rounded(40, .heavy)).monospacedDigit()
            Text("depuis la sonnerie").font(Theme.rounded(12, .semibold)).foregroundStyle(.secondary)
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity)
    }

    private var elapsed: String {
        let s = max(0, Int(now.timeIntervalSince(session.fireDate)))
        return String(format: "%02d:%02d", s / 60, s % 60)
    }

    private var scenePlayers: [ScenePlayer] {
        live.participants.prefix(4).map { p in
            let state: CharacterState
            switch p.status {
            case .sleeping: state = .sleeping
            case .awake: state = .idle
            case .inProgress: state = .exercising(p.mission?.kind ?? .math)
            case .completed: state = p.rank == 1 ? .celebrating : .idle
            case .failed: state = .defeated
            }
            return ScenePlayer(id: p.userID, name: p.username, avatar: live.avatar(for: p.userID), state: state,
                               pulse: live.pulse(for: p.userID))
        }
    }
}

struct ParticipantRow: View {
    let position: Int
    let participant: ParticipantResult
    let avatar: AvatarConfig
    let isMe: Bool
    let alarmAt: Date

    var body: some View {
        HStack(spacing: 12) {
            Text(participant.status == .completed ? "\(participant.rank ?? position)" : "–")
                .font(Theme.rounded(18, .heavy))
                .frame(width: 28)
                .foregroundStyle(participant.rank == 1 ? Theme.amber : .secondary)
            AvatarBadge(avatar: avatar, size: 42, name: participant.username)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(participant.username + (isMe ? " (moi)" : "")).font(Theme.rounded(16, .heavy))
                    if participant.rank == 1 { Image(systemName: "crown.fill").foregroundStyle(Theme.amber) }
                }
                Text(detail).font(Theme.rounded(12, .semibold)).foregroundStyle(.secondary)
                ProgressView(value: participant.status == .completed ? 1 : participant.progress)
                    .tint(participant.status == .completed ? Theme.success : Theme.sunrise)
            }
        }
        .padding(14)
        .background(isMe ? Theme.sunrise.opacity(0.1) : Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var detail: String {
        var parts = [participant.status.title]
        if let woke = participant.wokeAt { parts.append("réveillé à \(woke.formatted(date: .omitted, time: .shortened))") }
        if let done = participant.completedAt {
            let s = Int(done.timeIntervalSince(alarmAt))
            parts.append("en \(s / 60) min \(s % 60) s")
        }
        return parts.joined(separator: " · ")
    }
}
