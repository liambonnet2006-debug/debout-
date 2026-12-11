import SwiftUI
import RealityKit
import UIKit
import Combine
import simd
import DeboutCore

/// Un joueur dans la scène 3D.
struct ScenePlayer: Identifiable, Equatable {
    var id: UUID
    var name: String
    var avatar: AvatarConfig
    var state: CharacterState
    /// Incrémenté à chaque répétition validée → petit rebond.
    var pulse: Int = 0
}

/// Contrôleur RealityKit : construit la chambre (ou le dortoir en compétition)
/// et anime les personnages à chaque image.
@MainActor
final class RoomSceneController {
    let arView: ARView
    private let world = AnchorEntity(world: .zero)
    private let camera = PerspectiveCamera()
    private var roomEntity = Entity()
    private var rigs: [UUID: CharacterRig] = [:]
    private var blankets: [UUID: ModelEntity] = [:]
    private var labels: [UUID: Entity] = [:]
    private var pulses: [UUID: Int] = [:]
    private var zzz: [ModelEntity] = []
    private var confetti: [(entity: ModelEntity, velocity: SIMD3<Float>, spin: Float)] = []
    private var updateSubscription: Cancellable?
    private var builtSignature = ""
    private var time: Float = 0

    // Caméra orbitale
    private var yaw: Float = .deg(28)
    private var pitch: Float = .deg(28)
    private var distance: Float = 4.2
    private var target: SIMD3<Float> = [0, 0.55, -0.4]

    init() {
        arView = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        arView.renderOptions.insert(.disableMotionBlur)
        arView.environment.background = .color(UIColor(HexColor("#FFE0C2")))
        arView.scene.addAnchor(world)
        camera.camera.fieldOfViewInDegrees = 42
        world.addChild(camera)
        world.addChild(roomEntity)

        let sun = DirectionalLight()
        sun.light.intensity = 2600
        sun.light.color = UIColor(red: 1, green: 0.95, blue: 0.88, alpha: 1)
        sun.shadow = DirectionalLightComponent.Shadow(maximumDistance: 8, depthBias: 1.5)
        sun.look(at: .zero, from: [2.5, 4, 3], relativeTo: nil)
        world.addChild(sun)

        updateSubscription = arView.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            MainActor.assumeIsolated { self?.tick(Float(event.deltaTime)) }
        }
        updateCamera()
    }

    // MARK: Configuration

    /// Reconstruit la scène si la structure change (joueurs, chambre), sinon met à jour les états.
    func apply(room: RoomConfig, players: [ScenePlayer], background: UIColor) {
        arView.environment.background = .color(background)
        let signature = "\(room.hashValue)-" + players.map { "\($0.id)\($0.avatar.hashValue)\($0.name)" }.joined()
        if signature != builtSignature {
            builtSignature = signature
            rebuild(room: room, players: players)
        }
        for player in players {
            guard let rig = rigs[player.id] else { continue }
            rig.setState(player.state)
            if let old = pulses[player.id], old != player.pulse { rig.pulse() }
            pulses[player.id] = player.pulse
            if player.state == .celebrating, confetti.isEmpty { burstConfetti(at: rig.standPosition + [0, 1.2, 0]) }
        }
    }

    private func rebuild(room: RoomConfig, players: [ScenePlayer]) {
        roomEntity.removeFromParent()
        roomEntity = Entity()
        world.addChild(roomEntity)
        rigs = [:]; blankets = [:]; labels = [:]; pulses = [:]; zzz = []

        let count = max(1, players.count)
        let spacing: Float = 1.35
        let width = max(3.2, Float(count) * spacing + 0.9)
        let depth: Float = 3.2
        RoomBuilder.buildShell(into: roomEntity, room: room, width: width, depth: depth, decorations: count == 1)

        for (i, player) in players.enumerated() {
            let x = (Float(i) - Float(count - 1) / 2) * spacing - (count == 1 ? 0.45 : 0)
            let bed = RoomBuilder.bed(room: room, blanket: count == 1 ? room.blanket : player.avatar.outfit)
            bed.root.position = [x, 0, -depth / 2 + 0.55]
            roomEntity.addChild(bed.root)
            blankets[player.id] = bed.blanket

            let rig = CharacterRig(avatar: player.avatar)
            // Pied du matelas, posé sur le matelas (épaisseur du buste / 2).
            rig.bedPosition = bed.root.position + [0.47, RoomBuilder.mattressTop + 0.1, 0]
            rig.standPosition = bed.root.position + [0.05, 0, 0.95]
            rig.facingYaw = .deg(-12)
            rig.setState(player.state)
            rig.snapToState()
            roomEntity.addChild(rig.root)
            rigs[player.id] = rig
            pulses[player.id] = player.pulse

            if count > 1 {
                let label = RoomBuilder.nameLabel(player.name)
                label.position = bed.root.position + [0, 1.45, 0.2]
                roomEntity.addChild(label)
                labels[player.id] = label
            }
        }

        // Zzz flottants
        let zMaterial = UnlitMaterial(color: UIColor(white: 1, alpha: 1))
        for _ in 0..<3 {
            let z = ModelEntity(mesh: .generateText("z", extrusionDepth: 0.01, font: .systemFont(ofSize: 0.14, weight: .heavy)),
                                materials: [zMaterial])
            z.components.set(OpacityComponent(opacity: 0))
            roomEntity.addChild(z)
            zzz.append(z)
        }

        target = [0, 0.55, -0.35]
        distance = count == 1 ? 4.2 : 3.2 + width * 0.55
        updateCamera()
    }

    // MARK: Boucle d'animation

    private func tick(_ dt: Float) {
        let dt = min(dt, 1.0 / 20.0)
        time += dt
        for (id, rig) in rigs {
            rig.update(dt: dt)
            // La couette est gonflée quand le personnage dort, repliée sinon.
            if let blanket = blankets[id] {
                let sleeping = rig.state == .sleeping
                let targetY: Float = sleeping ? RoomBuilder.mattressTop + 0.13 : RoomBuilder.mattressTop + 0.02
                let targetScaleX: Float = sleeping ? 1 : 0.45
                let k = 1 - exp(-dt * 6)
                blanket.position.y += (targetY - blanket.position.y) * k
                blanket.position.x += ((sleeping ? 0.12 : 0.32) - blanket.position.x) * k
                blanket.scale.x += (targetScaleX - blanket.scale.x) * k
            }
        }
        animateZzz()
        animateConfetti(dt)
    }

    private func animateZzz() {
        let sleeper = rigs.values.first { $0.state == .sleeping }
        for (i, z) in zzz.enumerated() {
            guard let sleeper else { z.components.set(OpacityComponent(opacity: 0)); continue }
            let phase = (time * 0.45 + Float(i) / 3).truncatingRemainder(dividingBy: 1)
            let head = sleeper.bedPosition + [-0.75, 0.35, 0]
            z.position = head + [0.08 * sin(phase * 6), phase * 0.6, 0.05]
            z.scale = SIMD3(repeating: 0.6 + phase)
            z.components.set(OpacityComponent(opacity: sin(phase * .pi)))
        }
    }

    private func burstConfetti(at origin: SIMD3<Float>) {
        let colors = ["#FF7A45", "#FFC53D", "#36CFC9", "#597EF7", "#F759AB", "#73D13D"].map { HexColor($0) }
        for i in 0..<60 {
            let piece = ModelEntity(mesh: .generateBox(width: 0.04, height: 0.005, depth: 0.025),
                                    materials: [UnlitMaterial(color: UIColor(colors[i % colors.count]))])
            piece.position = origin
            roomEntity.addChild(piece)
            let v = SIMD3<Float>(.random(in: -1.4...1.4), .random(in: 1.2...2.8), .random(in: -0.8...1.4))
            confetti.append((piece, v, .random(in: 4...12)))
        }
    }

    private func animateConfetti(_ dt: Float) {
        guard !confetti.isEmpty else { return }
        for i in confetti.indices {
            confetti[i].velocity.y -= 3.2 * dt
            confetti[i].velocity *= (1 - 0.8 * dt)
            let e = confetti[i].entity
            e.position += confetti[i].velocity * dt
            if e.position.y < 0.01 { e.position.y = 0.01; confetti[i].velocity = .zero }
            e.orientation = .euler(x: time * confetti[i].spin, z: time * confetti[i].spin * 0.7)
        }
        // Relance tant que la fête continue.
        if confetti.allSatisfy({ $0.velocity == .zero }) {
            for c in confetti { c.entity.removeFromParent() }
            confetti.removeAll()
        }
    }

    // MARK: Caméra

    func orbit(by translation: CGSize) {
        yaw = min(.deg(70), max(-.deg(70), yaw - Float(translation.width) * 0.006))
        pitch = min(.deg(55), max(.deg(10), pitch + Float(translation.height) * 0.004))
        updateCamera()
    }

    func zoom(by scale: CGFloat) {
        distance = min(9, max(2.4, distance / Float(scale)))
        updateCamera()
    }

    private func updateCamera() {
        let offset = SIMD3<Float>(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)) * distance
        camera.look(at: target, from: target + offset, relativeTo: nil)
    }
}

/// Briques de construction de la chambre.
@MainActor
enum RoomBuilder {
    static let mattressTop: Float = 0.42

    static func buildShell(into parent: Entity, room: RoomConfig, width: Float, depth: Float, decorations: Bool) {
        let floor = LowPoly.entity(LowPoly.box(width, 0.12, depth), LowPoly.material(room.floor), at: [0, -0.06, 0])
        parent.addChild(floor)
        // Lattes de parquet
        let plank = LowPoly.material(UIColor(room.floor).withBrightness(0.9))
        var x = -width / 2 + 0.3
        while x < width / 2 {
            parent.addChild(LowPoly.entity(LowPoly.box(0.012, 0.002, depth), plank, at: [x, 0.001, 0]))
            x += 0.3
        }
        let wall = LowPoly.material(room.wall)
        parent.addChild(LowPoly.entity(LowPoly.box(width, 2.2, 0.12), wall, at: [0, 1.1, -depth / 2]))
        parent.addChild(LowPoly.entity(LowPoly.box(0.12, 2.2, depth), wall, at: [-width / 2, 1.1, 0]))
        // Plinthes
        let trim = LowPoly.material(UIColor.white)
        parent.addChild(LowPoly.entity(LowPoly.box(width, 0.08, 0.02), trim, at: [0, 0.04, -depth / 2 + 0.07]))

        // Fenêtre avec ciel selon l'heure
        let window = Entity()
        window.position = [width / 2 - 0.95, 1.35, -depth / 2 + 0.065]
        window.addChild(LowPoly.entity(LowPoly.box(0.95, 0.75, 0.03, corner: 0.02), trim))
        let skyColor = UIColor(Theme.skyColors().first ?? .blue)
        window.addChild(LowPoly.entity(LowPoly.box(0.85, 0.65, 0.02), UnlitMaterial(color: skyColor), at: [0, 0, 0.01]))
        window.addChild(LowPoly.entity(LowPoly.box(0.03, 0.65, 0.03), LowPoly.material(UIColor.white), at: [0, 0, 0.02]))
        let hour = Calendar.current.component(.hour, from: Date())
        let isNight = hour < 6 || hour >= 21
        window.addChild(LowPoly.entity(LowPoly.icosphere(radius: 0.08, subdivisions: 1),
                                       UnlitMaterial(color: isNight ? UIColor(white: 0.95, alpha: 1) : UIColor(HexColor("#FFD24A"))),
                                       at: [0.22, 0.14, 0.025]))
        parent.addChild(window)

        guard decorations else { return }
        let d = room.decorations
        if d.contains(.rug) {
            parent.addChild(LowPoly.entity(.generateCylinder(height: 0.01, radius: 0.75),
                                           LowPoly.material(HexColor("#F3B4C6")), at: [0.35, 0.006, 0.45]))
        }
        if d.contains(.plant) {
            let plant = Entity()
            plant.position = [width / 2 - 0.35, 0, -depth / 2 + 0.4]
            plant.addChild(LowPoly.entity(.generateCylinder(height: 0.28, radius: 0.13), LowPoly.material(HexColor("#D9734E")), at: [0, 0.14, 0]))
            let leaf = LowPoly.material(HexColor("#4CAF50"))
            for (i, p) in [SIMD3<Float>(0, 0.45, 0), [0.08, 0.6, 0.03], [-0.07, 0.55, -0.02], [0.0, 0.72, 0.0]].enumerated() {
                plant.addChild(LowPoly.entity(LowPoly.icosphere(radius: 0.14 - Float(i) * 0.015, subdivisions: 0, jitter: 0.18, seed: UInt64(i + 3)), leaf, at: p))
            }
            parent.addChild(plant)
        }
        if d.contains(.lamp) {
            let lamp = Entity()
            lamp.position = [0.55, 0, -depth / 2 + 0.35]
            lamp.addChild(LowPoly.entity(LowPoly.box(0.42, 0.45, 0.36, corner: 0.03), LowPoly.material(HexColor("#B8835A")), at: [0, 0.225, 0]))
            lamp.addChild(LowPoly.entity(.generateCylinder(height: 0.22, radius: 0.02), LowPoly.material(UIColor.white), at: [0, 0.56, 0]))
            lamp.addChild(LowPoly.entity(.generateCone(height: 0.2, radius: 0.13),
                                         LowPoly.material(UIColor(HexColor("#FFE58F")), emissive: 1.5), at: [0, 0.72, 0]))
            let glow = PointLight()
            glow.light.color = UIColor(HexColor("#FFD591"))
            glow.light.intensity = 900
            glow.light.attenuationRadius = 2.5
            glow.position = [0, 0.75, 0.1]
            lamp.addChild(glow)
            parent.addChild(lamp)
        }
        if d.contains(.poster) {
            let poster = Entity()
            poster.position = [-0.45, 1.5, -depth / 2 + 0.07]
            poster.addChild(LowPoly.entity(LowPoly.box(0.6, 0.8, 0.01), LowPoly.material(HexColor("#2E3047"))))
            let colors = ["#FF7A45", "#FFC53D", "#36CFC9"]
            for (i, c) in colors.enumerated() {
                // Disques (cylindres couchés) face à la pièce : soleil stylisé.
                let disc = LowPoly.entity(.generateCylinder(height: 0.01, radius: 0.18 - Float(i) * 0.05),
                                          UnlitMaterial(color: UIColor(HexColor(c))), at: [0, -0.08, 0.01 + Float(i) * 0.004])
                disc.orientation = .euler(x: .pi / 2)
                poster.addChild(disc)
            }
            parent.addChild(poster)
        }
        if d.contains(.shelf) || d.contains(.trophy) {
            let shelf = Entity()
            shelf.position = [-width / 2 + 0.08, 1.25, 0.35]
            shelf.addChild(LowPoly.entity(LowPoly.box(0.25, 0.04, 0.9), LowPoly.material(HexColor("#8C5A3C"))))
            if d.contains(.shelf) {
                let bookColors = ["#597EF7", "#F759AB", "#73D13D", "#FFC53D"]
                for (i, c) in bookColors.enumerated() {
                    shelf.addChild(LowPoly.entity(LowPoly.box(0.16, 0.2, 0.05), LowPoly.material(HexColor(c)), at: [0, 0.12, -0.35 + Float(i) * 0.07]))
                }
            }
            if d.contains(.trophy) {
                let gold = LowPoly.material(HexColor("#FFD24A"), roughness: 0.25)
                shelf.addChild(LowPoly.entity(LowPoly.box(0.1, 0.04, 0.1), gold, at: [0, 0.04, 0.25]))
                shelf.addChild(LowPoly.entity(.generateCone(height: 0.16, radius: 0.07), gold, at: [0, 0.14, 0.25]))
            }
            parent.addChild(shelf)
        }
        if d.contains(.neon) {
            parent.addChild(LowPoly.entity(LowPoly.box(1.1, 0.04, 0.03, corner: 0.015),
                                           LowPoly.material(UIColor(HexColor("#F759AB")), emissive: 4), at: [-0.45, 2.0, -depth / 2 + 0.08]))
        }
    }

    struct Bed { let root: Entity; let blanket: ModelEntity }

    static func bed(room: RoomConfig, blanket blanketColor: HexColor) -> Bed {
        let root = Entity()
        let wood = LowPoly.material(room.bed)
        root.addChild(LowPoly.entity(LowPoly.box(1.12, 0.28, 0.74, corner: 0.03), wood, at: [0, 0.14, 0]))
        root.addChild(LowPoly.entity(LowPoly.box(0.06, 0.75, 0.74, corner: 0.02), wood, at: [-0.56, 0.375, 0]))
        root.addChild(LowPoly.entity(LowPoly.box(1.04, 0.14, 0.66, corner: 0.05), LowPoly.material(UIColor(white: 0.97, alpha: 1)),
                                     at: [0, mattressTop - 0.07, 0]))
        root.addChild(LowPoly.entity(LowPoly.box(0.22, 0.08, 0.46, corner: 0.04), LowPoly.material(UIColor(white: 1, alpha: 1)),
                                     at: [-0.4, mattressTop + 0.04, 0]))
        let blanket = LowPoly.entity(LowPoly.box(0.68, 0.05, 0.7, corner: 0.02), LowPoly.material(blanketColor), at: [0.12, mattressTop + 0.13, 0])
        root.addChild(blanket)
        return Bed(root: root, blanket: blanket)
    }

    static func nameLabel(_ name: String) -> Entity {
        let text = ModelEntity(mesh: .generateText(name, extrusionDepth: 0.01, font: .systemFont(ofSize: 0.12, weight: .heavy),
                                                   containerFrame: .zero, alignment: .center, lineBreakMode: .byTruncatingTail),
                               materials: [UnlitMaterial(color: UIColor(HexColor("#1F2340")))])
        let bounds = text.visualBounds(relativeTo: nil)
        text.position.x = -bounds.extents.x / 2
        let holder = Entity()
        holder.addChild(text)
        return holder
    }
}

private extension UIColor {
    func withBrightness(_ factor: CGFloat) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return UIColor(hue: h, saturation: s, brightness: b * factor, alpha: a)
    }
}

// MARK: - SwiftUI

/// Vue 3D intégrable dans SwiftUI. Glisser pour tourner autour, pincer pour zoomer.
struct RoomSceneView: UIViewRepresentable {
    var room: RoomConfig
    var players: [ScenePlayer]
    var background: Color = Color(hex: "#FFE0C2")
    var interactive = true

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> ARView {
        let controller = context.coordinator.controller
        let view = controller.arView
        if interactive {
            view.addGestureRecognizer(UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan(_:))))
            view.addGestureRecognizer(UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pinch(_:))))
        }
        controller.apply(room: room, players: players, background: UIColor(background))
        return view
    }

    func updateUIView(_ uiView: ARView, context: Context) {
        context.coordinator.controller.apply(room: room, players: players, background: UIColor(background))
    }

    @MainActor
    final class Coordinator: NSObject {
        let controller = RoomSceneController()

        @objc func pan(_ g: UIPanGestureRecognizer) {
            controller.orbit(by: CGSize(width: g.translation(in: g.view).x, height: g.translation(in: g.view).y))
            g.setTranslation(.zero, in: g.view)
        }

        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            controller.zoom(by: g.scale)
            g.scale = 1
        }
    }
}
