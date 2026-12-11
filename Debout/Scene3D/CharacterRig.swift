import RealityKit
import UIKit
import simd
import DeboutCore

/// État d'animation d'un personnage.
enum CharacterState: Equatable {
    case sleeping
    case idle
    case exercising(MissionKind)
    case celebrating
    case defeated
}

/// Pose articulée. Toutes les transitions passent par un mélange (`mix`) image par image,
/// ce qui donne des animations fluides sans clips pré-enregistrés.
struct Pose {
    var position: SIMD3<Float> = .zero
    var rotation = simd_quatf(angle: 0, axis: [0, 1, 0])
    var spine: Float = 0           // inclinaison avant (+) du buste
    var headPitch: Float = 0
    var headYaw: Float = 0
    var armL = SIMD2<Float>(0, 0)  // x : tangage (− = vers l'avant), y : roulis (écartement)
    var armR = SIMD2<Float>(0, 0)
    var legL: Float = 0            // − = cuisse vers l'avant
    var legR: Float = 0
    var eyes: Float = 1            // 1 ouverts, 0 fermés
    var crouch: Float = 0          // abaissement des hanches (m)

    static func mix(_ a: Pose, _ b: Pose, _ t: Float) -> Pose {
        func l(_ x: Float, _ y: Float) -> Float { x + (y - x) * t }
        var p = Pose()
        p.position = a.position + (b.position - a.position) * t
        p.rotation = simd_slerp(a.rotation, b.rotation, t)
        p.spine = l(a.spine, b.spine)
        p.headPitch = l(a.headPitch, b.headPitch)
        p.headYaw = l(a.headYaw, b.headYaw)
        p.armL = a.armL + (b.armL - a.armL) * t
        p.armR = a.armR + (b.armR - a.armR) * t
        p.legL = l(a.legL, b.legL)
        p.legR = l(a.legR, b.legR)
        p.eyes = l(a.eyes, b.eyes)
        p.crouch = l(a.crouch, b.crouch)
        return p
    }
}

/// Personnage low-poly articulé, construit à partir de primitives.
@MainActor
final class CharacterRig {
    let root = Entity()
    private let hips = Entity()
    private let body = Entity()
    private let neck = Entity()
    private let shoulderL = Entity(), shoulderR = Entity()
    private let hipL = Entity(), hipR = Entity()
    private var eyeEntities: [ModelEntity] = []
    private let accessoryRoot = Entity()

    private(set) var state: CharacterState = .idle
    private var stateTime: Float = 0
    private var clock: Float = .random(in: 0...10)
    private var pulseTime: Float = 10
    private var current = Pose()

    /// Ancrages fournis par la scène : position couchée (dans le lit) et debout.
    var bedPosition: SIMD3<Float> = .zero
    var standPosition: SIMD3<Float> = [0, 0, 0.6]
    var facingYaw: Float = .deg(-15)

    private static let hipHeight: Float = 0.27

    init(avatar: AvatarConfig) {
        build(avatar)
        current.position = standPosition
    }

    // MARK: Construction

    private func build(_ avatar: AvatarConfig) {
        let skin = LowPoly.material(avatar.skin)
        let outfit = LowPoly.material(avatar.outfit)
        let pants = LowPoly.material(avatar.pants)
        let hair = LowPoly.material(avatar.hair)
        let dark = LowPoly.material(UIColor(white: 0.08, alpha: 1), roughness: 0.4)
        let shoe = LowPoly.material(UIColor(white: 0.95, alpha: 1))

        root.addChild(hips)
        hips.position = [0, Self.hipHeight, 0]
        hips.addChild(body)

        // Buste
        body.addChild(LowPoly.entity(LowPoly.box(0.30, 0.30, 0.20, corner: 0.06), outfit, at: [0, 0.15, 0]))
        // Cou + tête
        neck.position = [0, 0.30, 0]
        body.addChild(neck)
        neck.addChild(LowPoly.entity(LowPoly.icosphere(radius: 0.17, subdivisions: 1), skin, at: [0, 0.17, 0]))
        // Joues
        let blush = LowPoly.material(UIColor(red: 1, green: 0.55, blue: 0.55, alpha: 1))
        for x: Float in [-0.09, 0.09] {
            neck.addChild(LowPoly.entity(LowPoly.box(0.04, 0.02, 0.01, corner: 0.005), blush, at: [x, 0.13, 0.155]))
        }
        // Yeux
        for x: Float in [-0.06, 0.06] {
            let eye = LowPoly.entity(LowPoly.box(0.035, 0.05, 0.02, corner: 0.012), dark, at: [x, 0.19, 0.155])
            neck.addChild(eye)
            eyeEntities.append(eye)
        }
        // Cheveux
        addHair(avatar.hairStyle, material: hair)
        // Accessoire
        neck.addChild(accessoryRoot)
        addAccessory(avatar.accessory)

        // Bras (pivot à l'épaule)
        for (pivot, x) in [(shoulderL, Float(-0.19)), (shoulderR, Float(0.19))] {
            pivot.position = [x, 0.27, 0]
            body.addChild(pivot)
            pivot.addChild(LowPoly.entity(LowPoly.box(0.08, 0.24, 0.08, corner: 0.03), outfit, at: [0, -0.11, 0]))
            pivot.addChild(LowPoly.entity(LowPoly.icosphere(radius: 0.045, subdivisions: 0), skin, at: [0, -0.25, 0]))
        }
        // Jambes (pivot à la hanche)
        for (pivot, x) in [(hipL, Float(-0.08)), (hipR, Float(0.08))] {
            pivot.position = [x, 0, 0]
            hips.addChild(pivot)
            pivot.addChild(LowPoly.entity(LowPoly.box(0.11, 0.24, 0.12, corner: 0.03), pants, at: [0, -0.12, 0]))
            pivot.addChild(LowPoly.entity(LowPoly.box(0.12, 0.05, 0.17, corner: 0.02), shoe, at: [0, -0.245, 0.02]))
        }
    }

    private func addHair(_ style: HairStyle, material: PhysicallyBasedMaterial) {
        guard style != .bald else { return }
        let cap = LowPoly.entity(LowPoly.icosphere(radius: 0.18, subdivisions: 1), material, at: [0, 0.23, -0.02])
        cap.scale = [1.02, 0.62, 1.0]
        neck.addChild(cap)
        switch style {
        case .tuft:
            let tuft = LowPoly.entity(.generateCone(height: 0.12, radius: 0.05), material, at: [0.03, 0.37, 0.02])
            tuft.orientation = .euler(z: .deg(-20))
            neck.addChild(tuft)
        case .bun:
            neck.addChild(LowPoly.entity(LowPoly.icosphere(radius: 0.07, subdivisions: 0), material, at: [0, 0.36, -0.08]))
        default:
            break
        }
    }

    private func addAccessory(_ accessory: Accessory) {
        switch accessory {
        case .none:
            break
        case .cap:
            let red = LowPoly.material(HexColor("#E8423F"))
            accessoryRoot.addChild(LowPoly.entity(.generateCylinder(height: 0.08, radius: 0.175), red, at: [0, 0.31, -0.01]))
            accessoryRoot.addChild(LowPoly.entity(LowPoly.box(0.24, 0.02, 0.14, corner: 0.01), red, at: [0, 0.28, 0.17]))
        case .glasses:
            let frame = LowPoly.material(UIColor(white: 0.1, alpha: 1), roughness: 0.3)
            for x: Float in [-0.065, 0.065] {
                accessoryRoot.addChild(LowPoly.entity(LowPoly.box(0.09, 0.07, 0.015, corner: 0.02), frame, at: [x, 0.19, 0.17]))
            }
            accessoryRoot.addChild(LowPoly.entity(LowPoly.box(0.05, 0.015, 0.015), frame, at: [0, 0.2, 0.17]))
        case .headphones:
            let mat = LowPoly.material(HexColor("#2B2D42"), roughness: 0.4)
            let accent = LowPoly.material(HexColor("#36CFC9"))
            accessoryRoot.addChild(LowPoly.entity(LowPoly.box(0.36, 0.03, 0.05, corner: 0.012), mat, at: [0, 0.37, 0]))
            for x: Float in [-0.18, 0.18] {
                accessoryRoot.addChild(LowPoly.entity(LowPoly.box(0.03, 0.17, 0.05, corner: 0.012), mat, at: [x, 0.28, 0]))
                let cup = LowPoly.entity(.generateCylinder(height: 0.05, radius: 0.06), accent, at: [x, 0.18, 0])
                cup.orientation = .euler(z: .pi / 2)
                accessoryRoot.addChild(cup)
            }
        case .beanie:
            let wool = LowPoly.material(HexColor("#FFC53D"))
            let hat = LowPoly.entity(LowPoly.icosphere(radius: 0.185, subdivisions: 1), wool, at: [0, 0.26, -0.01])
            hat.scale = [1.04, 0.7, 1.04]
            accessoryRoot.addChild(hat)
            accessoryRoot.addChild(LowPoly.entity(LowPoly.icosphere(radius: 0.045, subdivisions: 0), wool, at: [0, 0.4, -0.01]))
        case .crown:
            let gold = LowPoly.material(HexColor("#FFD24A"), roughness: 0.25)
            accessoryRoot.addChild(LowPoly.entity(.generateCylinder(height: 0.07, radius: 0.13), gold, at: [0, 0.37, 0]))
            for i in 0..<5 {
                let a = Float(i) / 5 * 2 * .pi
                accessoryRoot.addChild(LowPoly.entity(.generateCone(height: 0.08, radius: 0.03), gold,
                                                      at: [cos(a) * 0.11, 0.44, sin(a) * 0.11]))
            }
        }
    }

    // MARK: États

    func setState(_ newState: CharacterState) {
        guard newState != state else { return }
        state = newState
        stateTime = 0
    }

    /// Petit rebond (une répétition validée, par ex.).
    func pulse() { pulseTime = 0 }

    /// Place directement le personnage dans sa pose cible (sans transition).
    func snapToState() {
        current = targetPose()
        apply(current)
    }

    // MARK: Animation

    func update(dt: Float) {
        clock += dt
        stateTime += dt
        pulseTime += dt
        current = Pose.mix(current, targetPose(), 1 - exp(-dt * 9))
        apply(current)
    }

    private var standingRotation: simd_quatf { .euler(y: facingYaw) }

    /// Couché sur le dos, visage vers le haut, tête vers −x.
    private static let lyingRotation = simd_quatf(simd_float3x3(columns: ([0, 0, -1], [-1, 0, 0], [0, 1, 0])))
    /// À plat ventre (pompes), tête vers −x.
    private static let proneRotation = simd_quatf(simd_float3x3(columns: ([0, 0, 1], [-1, 0, 0], [0, -1, 0])))

    private func targetPose() -> Pose {
        var p = Pose()
        p.position = standPosition
        p.rotation = standingRotation
        let t = clock

        switch state {
        case .sleeping:
            p.position = bedPosition
            p.rotation = Self.lyingRotation
            p.eyes = 0
            p.crouch = -0.004 * sin(t * 1.6)          // respiration
            p.armL = [0, .deg(8)]; p.armR = [0, .deg(-8)]

        case .idle:
            p.position.y += 0.005 * sin(t * 2)
            p.headYaw = .deg(12) * sin(t * 0.5)
            p.armL = [.deg(4) * sin(t * 2), .deg(6)]
            p.armR = [-.deg(4) * sin(t * 2), .deg(-6)]
            p.eyes = blink(t)

        case .exercising(let kind):
            p.eyes = blink(t)
            switch kind {
            case .squats:
                let s = (1 - cos(t * 3.2)) / 2
                p.crouch = 0.13 * s
                p.legL = -.deg(75) * s; p.legR = p.legL
                p.spine = .deg(25) * s
                p.armL = [-.deg(85), .deg(5)]; p.armR = [-.deg(85), .deg(-5)]
            case .pushups:
                let s = (1 + sin(t * 3.6)) / 2
                p.rotation = Self.proneRotation
                p.position = standPosition + [0.35, 0.12 + 0.13 * s, 0]
                p.armL = [-.deg(90), 0]; p.armR = [-.deg(90), 0]
                p.headPitch = -.deg(20)
            case .steps:
                let w = sin(t * 7)
                p.legL = .deg(28) * w; p.legR = -.deg(28) * w
                p.armL = [-.deg(30) * w, .deg(6)]; p.armR = [.deg(30) * w, .deg(-6)]
                p.position.y += 0.02 * abs(cos(t * 7))
            case .shake:
                p.armR = [-.deg(150), .deg(-10) + .deg(18) * sin(t * 38)]
                p.armL = [0, .deg(8)]
                p.position.x += 0.01 * sin(t * 38)
            case .math, .memory:
                p.armL = [-.deg(55), .deg(-20)]; p.armR = [-.deg(55), .deg(20)]
                p.headPitch = .deg(18)
                p.headYaw = .deg(8) * sin(t * 1.3)
            case .bedPhoto, .objectPhoto, .qrCode, .barcode:
                p.armL = [-.deg(95), .deg(-15)]; p.armR = [-.deg(95), .deg(15)]
                p.headPitch = .deg(5)
                p.rotation = .euler(y: facingYaw + .deg(35) * sin(t * 0.8))
            }

        case .celebrating:
            let jump = abs(sin(t * 5.5))
            p.position.y += 0.28 * jump
            p.rotation = .euler(y: t * 2.4)
            p.armL = [-.deg(10), .deg(160)]; p.armR = [-.deg(10), .deg(-160)]
            p.legL = -.deg(15) * jump; p.legR = .deg(10) * jump
            p.eyes = 0.45

        case .defeated:
            p.spine = .deg(22)
            p.headPitch = .deg(30)
            p.armL = [-.deg(12), .deg(3)]; p.armR = [-.deg(12), .deg(-3)]
            p.position.x += 0.01 * sin(t * 0.9)
            p.eyes = 0.35
        }

        // Saut de réveil : sortie du lit.
        if state != .sleeping, stateTime < 0.7 {
            p.position.y += 0.35 * sin(stateTime / 0.7 * .pi)
        }
        return p
    }

    private func blink(_ t: Float) -> Float {
        t.truncatingRemainder(dividingBy: 3.7) < 0.12 ? 0.1 : 1
    }

    private func apply(_ p: Pose) {
        root.position = p.position
        root.orientation = p.rotation
        let bounce: Float = pulseTime < 0.35 ? 0.12 * sin(pulseTime / 0.35 * .pi) : 0
        hips.position = [0, Self.hipHeight - p.crouch, 0]
        hips.scale = [1 + bounce * 0.5, 1 - bounce, 1 + bounce * 0.5]
        body.orientation = .euler(x: p.spine)
        neck.orientation = .euler(x: p.headPitch, y: p.headYaw)
        shoulderL.orientation = .euler(x: p.armL.x, z: -p.armL.y)
        shoulderR.orientation = .euler(x: p.armR.x, z: -p.armR.y)
        hipL.orientation = .euler(x: p.legL)
        hipR.orientation = .euler(x: p.legR)
        for eye in eyeEntities { eye.scale = [1, max(0.12, p.eyes), 1] }
    }
}
