import SwiftUI
import AVFoundation
import DeboutCore

// MARK: - Calcul mental

struct MathMissionView: View {
    @Binding var progress: MissionProgress
    @State private var problems: [MathProblem] = []
    @State private var answer = ""
    @State private var wrong = 0
    @FocusState private var focused: Bool

    var body: some View {
        Card {
            VStack(spacing: 18) {
                if progress.current < problems.count {
                    Text(problems[progress.current].text + " = ?")
                        .font(Theme.rounded(40, .heavy))
                        .frame(maxWidth: .infinity)
                        .modifier(ShakeEffect(shakes: CGFloat(wrong)))
                        .animation(.default, value: wrong)
                    TextField("Réponse", text: $answer)
                        .keyboardType(.numbersAndPunctuation)
                        .font(Theme.rounded(28, .bold))
                        .multilineTextAlignment(.center)
                        .padding(14)
                        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 16))
                        .focused($focused)
                        .onSubmit(check)
                    Button("Valider", action: check).buttonStyle(.chunky)
                }
            }
        }
        .onAppear {
            if problems.isEmpty {
                problems = MathProblemFactory.series(count: progress.target, difficulty: progress.mission.difficulty,
                                                     seed: UInt64.random(in: 1...UInt64.max))
            }
            focused = true
        }
    }

    private func check() {
        guard progress.current < problems.count else { return }
        if problems[progress.current].check(answer) {
            Haptics.tap()
            progress.update(current: progress.current + 1)
            answer = ""
            if progress.current >= progress.target { progress.markValidated(by: .arithmetic) }
        } else {
            Haptics.error()
            wrong += 1
            answer = ""
        }
    }
}

struct ShakeEffect: GeometryEffect {
    var shakes: CGFloat
    var animatableData: CGFloat {
        get { shakes }
        set { shakes = newValue }
    }
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 10 * sin(shakes * .pi * 4), y: 0))
    }
}

// MARK: - Secouer

struct ShakeMissionView: View {
    @Binding var progress: MissionProgress
    @State private var validator = ShakeValidator()

    var body: some View {
        Card {
            VStack(spacing: 14) {
                Image(systemName: "iphone.radiowaves.left.and.right")
                    .font(.system(size: 56, weight: .bold)).foregroundStyle(Theme.sunrise)
                    .symbolEffect(.wiggle, options: .repeating)
                Text("Secoue ton téléphone énergiquement !").font(Theme.rounded(18, .heavy))
                if !validator.isAvailable { ErrorBanner(message: "Accéléromètre indisponible.") }
            }
            .frame(maxWidth: .infinity)
        }
        .onAppear { validator.start() }
        .onDisappear { validator.stop() }
        .onChange(of: validator.count) { _, n in
            progress.update(current: n)
            if n >= progress.target { progress.markValidated(by: .accelerometer); validator.stop() }
        }
    }
}

// MARK: - Marche

struct StepsMissionView: View {
    @Binding var progress: MissionProgress
    @State private var validator = StepValidator()

    var body: some View {
        Card {
            VStack(spacing: 12) {
                Image(systemName: "figure.walk.motion").font(.system(size: 52, weight: .bold)).foregroundStyle(Theme.mint)
                Text("Marche avec ton téléphone en main ou en poche.").font(Theme.rounded(17, .heavy)).multilineTextAlignment(.center)
                Text("Le podomètre de l'iPhone met à jour le compteur toutes les quelques secondes.")
                    .font(Theme.rounded(13, .medium)).foregroundStyle(.secondary).multilineTextAlignment(.center)
                if let error = validator.error { ErrorBanner(message: error) }
            }
            .frame(maxWidth: .infinity)
        }
        .onAppear { validator.start() }
        .onDisappear { validator.stop() }
        .onChange(of: validator.steps) { _, n in
            progress.update(current: n)
            if n >= progress.target { progress.markValidated(by: .pedometer); validator.stop() }
        }
    }
}

// MARK: - Pompes

struct PushupsMissionView: View {
    @Binding var progress: MissionProgress
    @State private var validator = PushupValidator()
    @State private var started = false

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                Label("Pose le téléphone au sol, écran vers le haut, sous ton visage.", systemImage: "1.circle.fill")
                Label("À chaque pompe, approche ton nez de l'écran : l'écran s'éteint, un « tic » confirme.", systemImage: "2.circle.fill")
                Label("Ne touche pas l'écran avec la main : seul le capteur de proximité compte.", systemImage: "3.circle.fill")
                if !validator.isAvailable {
                    ErrorBanner(message: "Capteur de proximité indisponible sur cet appareil.")
                }
                Button(started ? "C'est parti !" : "Je suis en position") {
                    started = true
                    validator.start()
                }
                .buttonStyle(.chunky)
                .disabled(started)
            }
            .font(Theme.rounded(15, .semibold))
        }
        .onDisappear { validator.stop() }
        .onChange(of: validator.count) { _, n in
            progress.update(current: n)
            if n >= progress.target {
                progress.markValidated(by: .proximitySensor)
                validator.stop()
            }
        }
    }
}

// MARK: - Squats (caméra + Vision)

@MainActor
@Observable
final class SquatSessionModel {
    let camera = CameraController()
    let analyzer = SquatPoseAnalyzer()
    var count = 0
    var kneeAngle: Double?
    var bodyVisible = false
    var error: String?

    func start() async {
        guard await CameraController.requestAccess() else { error = "Accès caméra refusé (Réglages > Debout)."; return }
        do {
            try camera.configure(mode: .video, position: .front)
        } catch { self.error = error.localizedDescription; return }
        let analyzer = analyzer
        camera.onFrame = { buffer in analyzer.process(buffer) }
        analyzer.onUpdate = { [weak self] count, angle, visible in
            self?.count = count
            self?.kneeAngle = angle
            self?.bodyVisible = visible
        }
        camera.start()
    }

    func stop() { camera.stop() }
}

struct SquatsMissionView: View {
    @Binding var progress: MissionProgress
    @State private var model = SquatSessionModel()

    var body: some View {
        VStack(spacing: 12) {
            CameraPreview(session: model.camera.session)
                .frame(height: 360)
                .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                .overlay(alignment: .top) {
                    Pill(text: model.bodyVisible ? "Corps détecté" : "Recule : jambes entières visibles",
                         symbol: model.bodyVisible ? "checkmark.circle.fill" : "figure.stand",
                         color: model.bodyVisible ? Theme.success : Theme.danger)
                        .padding(10)
                }
                .overlay(alignment: .bottom) {
                    if let a = model.kneeAngle {
                        Text("Genou : \(Int(a))°  (descends sous 110°)").font(Theme.rounded(13, .bold))
                            .padding(8).background(.ultraThinMaterial, in: Capsule()).padding(10)
                    }
                }
            Text("Pose le téléphone contre un mur, caméra frontale vers toi, à environ 2 m.")
                .font(Theme.rounded(13, .medium)).foregroundStyle(.secondary)
            if let e = model.error { ErrorBanner(message: e) }
        }
        .task { await model.start() }
        .onDisappear { model.stop() }
        .onChange(of: model.count) { _, n in
            progress.update(current: n)
            if n >= progress.target { progress.markValidated(by: .bodyPose); model.stop() }
        }
    }
}

// MARK: - Photo comparée à une référence (lit fait, objet)

@MainActor
@Observable
final class PhotoSessionModel {
    let camera = CameraController()
    var error: String?
    var lastSimilarity: Double?
    var analyzing = false

    func start() async {
        guard await CameraController.requestAccess() else { error = "Accès caméra refusé (Réglages > Debout)."; return }
        do { try camera.configure(mode: .photo, position: .back) } catch { self.error = error.localizedDescription; return }
        camera.start()
    }
}

struct PhotoMatchMissionView: View {
    @Binding var progress: MissionProgress
    let reference: MissionReference?
    let threshold: Float
    @Environment(AppModel.self) private var app
    @State private var model = PhotoSessionModel()

    var body: some View {
        VStack(spacing: 12) {
            ZStack(alignment: .topLeading) {
                CameraPreview(session: model.camera.session)
                    .frame(height: 380)
                    .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                if let ref = reference, let img = app.references.image(for: ref) {
                    Image(uiImage: img).resizable().scaledToFill()
                        .frame(width: 84, height: 112).clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(.white, lineWidth: 3))
                        .padding(10)
                        .accessibilityLabel("Photo de référence")
                }
            }
            Text("Cadre la scène comme sur ta photo de référence « \(reference?.name ?? "") ».")
                .font(Theme.rounded(14, .semibold)).multilineTextAlignment(.center)
            if let s = model.lastSimilarity, !progress.isValidated {
                ErrorBanner(message: "Ressemblance \(Int(s * 100)) % : pas assez proche de la référence. Réessaie en reprenant le même cadrage.")
            }
            if let e = model.error { ErrorBanner(message: e) }
            Button {
                Task { await captureAndCompare() }
            } label: {
                if model.analyzing { ProgressView().tint(.white) } else { Label("Prendre la photo", systemImage: "camera.fill") }
            }
            .buttonStyle(.chunky)
            .disabled(model.analyzing || reference == nil)
        }
        .task { await model.start() }
        .onDisappear { model.camera.stop() }
    }

    private func captureAndCompare() async {
        guard let ref = reference, let refImage = app.references.image(for: ref) else { return }
        model.analyzing = true
        defer { model.analyzing = false }
        do {
            let photo = try await model.camera.capturePhoto()
            let distance = try await Task.detached(priority: .userInitiated) { try PhotoMatcher.distance(photo, refImage) }.value
            model.lastSimilarity = PhotoMatch.similarity(distance: distance, threshold: threshold)
            if PhotoMatch.isMatch(distance: distance, threshold: threshold) {
                progress.completeBinary(by: .visionFeaturePrint)
                model.camera.stop()
            } else {
                Haptics.error()
            }
        } catch {
            model.error = error.localizedDescription
        }
    }
}

// MARK: - QR code

@MainActor
@Observable
final class QRSessionModel {
    let camera = CameraController()
    var error: String?
    var wrongCode = false

    func start(expected: String, mode: CameraController.Mode = .qr, onMatch: @escaping () -> Void) async {
        guard await CameraController.requestAccess() else { error = "Accès caméra refusé (Réglages > Debout)."; return }
        do { try camera.configure(mode: mode, position: .back) } catch { self.error = error.localizedDescription; return }
        camera.onQRCode = { [weak self] value in
            if value == expected {
                self?.camera.stop()
                onMatch()
            } else {
                self?.wrongCode = true
            }
        }
        camera.start()
    }
}

struct QRMissionView: View {
    @Binding var progress: MissionProgress
    let reference: MissionReference?
    var isBarcode = false
    @State private var model = QRSessionModel()

    var body: some View {
        VStack(spacing: 12) {
            CameraPreview(session: model.camera.session)
                .frame(height: 380)
                .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 24).stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: 4, dash: [18, 10]))
                        .frame(width: 220, height: 220)
                }
            Text(isBarcode ? "Va scanner le code-barres de « \(reference?.name ?? "") »."
                           : "Va scanner le QR code « \(reference?.name ?? "") ».").font(Theme.rounded(15, .semibold))
            if model.wrongCode {
                ErrorBanner(message: isBarcode ? "Ce n'est pas le bon produit." : "Ce n'est pas ton QR code Debout.")
            }
            if let e = model.error { ErrorBanner(message: e) }
        }
        .task {
            guard let expected = reference?.payload else { return }
            await model.start(expected: expected, mode: isBarcode ? .barcode : .qr) {
                progress.completeBinary(by: isBarcode ? .barcodePayload : .qrPayload)
            }
        }
        .onDisappear { model.camera.stop() }
    }
}


// MARK: - Mémoire

/// Grille 3×3 : la séquence s'allume, puis il faut la reproduire.
struct MemoryMissionView: View {
    @Binding var progress: MissionProgress
    @State private var game: MemoryChallenge
    @State private var lit: Int?
    @State private var showing = true
    @State private var flashError = false

    init(progress: Binding<MissionProgress>) {
        _progress = progress
        let m = progress.wrappedValue.mission
        _game = State(initialValue: MemoryChallenge(rounds: m.target, difficulty: m.difficulty,
                                                    seed: UInt64.random(in: 1...UInt64.max)))
    }

    var body: some View {
        VStack(spacing: 16) {
            Text(showing ? "Mémorise la séquence…" : "À toi ! (\(game.currentLength) cases)")
                .font(Theme.rounded(18, .heavy))
                .contentTransition(.opacity)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 3), spacing: 12) {
                ForEach(0..<MemoryChallenge.gridSize, id: \.self) { cell in
                    Button { tap(cell) } label: {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(lit == cell ? AnyShapeStyle(Theme.sunriseGradient) : AnyShapeStyle(Color.primary.opacity(0.08)))
                            .aspectRatio(1, contentMode: .fit)
                            .scaleEffect(lit == cell ? 1.06 : 1)
                    }
                    .buttonStyle(.plain)
                    .disabled(showing)
                    .accessibilityLabel("Case \(cell + 1)")
                }
            }
            .padding(4)
            .background(flashError ? Theme.danger.opacity(0.25) : .clear, in: RoundedRectangle(cornerRadius: 22))
            .animation(.spring(duration: 0.25), value: lit)
            Text("Erreurs : \(game.mistakes)").font(Theme.rounded(12, .semibold)).foregroundStyle(.secondary)
        }
        .task(id: game.completedRounds) { await play() }
    }

    private func play() async {
        showing = true
        try? await Task.sleep(for: .milliseconds(700))
        for cell in game.sequence {
            lit = cell
            try? await Task.sleep(for: .milliseconds(550))
            lit = nil
            try? await Task.sleep(for: .milliseconds(180))
        }
        showing = false
    }

    private func tap(_ cell: Int) {
        lit = cell
        Task { try? await Task.sleep(for: .milliseconds(150)); if lit == cell { lit = nil } }
        switch game.tap(cell) {
        case .correct: Haptics.tap()
        case .sequenceDone:
            progress.update(current: game.completedRounds)
        case .finished:
            progress.update(current: game.completedRounds)
            progress.markValidated(by: .memorySequence)
        case .mistake:
            Haptics.error()
            flashError = true
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                flashError = false
                await play()   // on remontre la même séquence
            }
        }
    }
}
