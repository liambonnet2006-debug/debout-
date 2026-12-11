import RealityKit
import UIKit
import simd
import DeboutCore

/// Fabrique de maillages low-poly à facettes (normales par face → rendu « flat shading »).
@MainActor
enum LowPoly {
    private static var cache: [String: MeshResource] = [:]

    /// Icosphère facettée. `jitter` déforme les sommets pour un aspect organique (feuillage, rochers).
    static func icosphere(radius: Float, subdivisions: Int = 1, jitter: Float = 0, seed: UInt64 = 1) -> MeshResource {
        let key = "ico-\(radius)-\(subdivisions)-\(jitter)-\(seed)"
        if let m = cache[key] { return m }

        let t: Float = (1 + sqrt(5)) / 2
        var verts: [SIMD3<Float>] = [
            [-1, t, 0], [1, t, 0], [-1, -t, 0], [1, -t, 0],
            [0, -1, t], [0, 1, t], [0, -1, -t], [0, 1, -t],
            [t, 0, -1], [t, 0, 1], [-t, 0, -1], [-t, 0, 1],
        ].map { simd_normalize($0) }
        var faces: [(Int, Int, Int)] = [
            (0, 11, 5), (0, 5, 1), (0, 1, 7), (0, 7, 10), (0, 10, 11),
            (1, 5, 9), (5, 11, 4), (11, 10, 2), (10, 7, 6), (7, 1, 8),
            (3, 9, 4), (3, 4, 2), (3, 2, 6), (3, 6, 8), (3, 8, 9),
            (4, 9, 5), (2, 4, 11), (6, 2, 10), (8, 6, 7), (9, 8, 1),
        ]
        for _ in 0..<max(0, subdivisions) {
            var midCache: [Int64: Int] = [:]
            func mid(_ a: Int, _ b: Int) -> Int {
                let k = Int64(min(a, b)) << 32 | Int64(max(a, b))
                if let i = midCache[k] { return i }
                verts.append(simd_normalize((verts[a] + verts[b]) / 2))
                midCache[k] = verts.count - 1
                return verts.count - 1
            }
            faces = faces.flatMap { f -> [(Int, Int, Int)] in
                let a = mid(f.0, f.1), b = mid(f.1, f.2), c = mid(f.2, f.0)
                return [(f.0, a, c), (f.1, b, a), (f.2, c, b), (a, b, c)]
            }
        }
        if jitter > 0 {
            var rng = SeededGenerator(seed: seed)
            verts = verts.map { $0 * (1 + Float.random(in: -jitter...jitter, using: &rng)) }
        }
        let mesh = flat(positions: verts.map { $0 * radius }, faces: faces)
        cache[key] = mesh
        return mesh
    }

    /// Construit un maillage à facettes : chaque triangle reçoit ses propres sommets et sa normale.
    /// Les normales sont orientées vers l'extérieur (depuis l'origine du maillage).
    static func flat(positions: [SIMD3<Float>], faces: [(Int, Int, Int)]) -> MeshResource {
        var p: [SIMD3<Float>] = []
        var n: [SIMD3<Float>] = []
        var idx: [UInt32] = []
        p.reserveCapacity(faces.count * 3)
        for f in faces {
            let a = positions[f.0]
            var b = positions[f.1], c = positions[f.2]
            var normal = simd_normalize(simd_cross(b - a, c - a))
            let centroid = (a + b + c) / 3
            if simd_dot(normal, centroid) < 0 {
                swap(&b, &c)
                normal = -normal
            }
            let base = UInt32(p.count)
            p += [a, b, c]
            n += [normal, normal, normal]
            idx += [base, base + 1, base + 2]
        }
        var descriptor = MeshDescriptor(name: "lowpoly")
        descriptor.positions = MeshBuffers.Positions(p)
        descriptor.normals = MeshBuffers.Normals(n)
        descriptor.primitives = .triangles(idx)
        return (try? MeshResource.generate(from: [descriptor])) ?? .generateSphere(radius: 0.01)
    }

    static func box(_ w: Float, _ h: Float, _ d: Float, corner: Float = 0) -> MeshResource {
        .generateBox(width: w, height: h, depth: d, cornerRadius: corner)
    }

    // MARK: Matériaux

    static func material(_ hex: HexColor, roughness: Float = 0.9) -> PhysicallyBasedMaterial {
        material(UIColor(hex), roughness: roughness)
    }

    static func material(_ color: UIColor, roughness: Float = 0.9, emissive: Float = 0) -> PhysicallyBasedMaterial {
        var m = PhysicallyBasedMaterial()
        m.baseColor = .init(tint: color)
        m.roughness = .init(floatLiteral: roughness)
        m.metallic = .init(floatLiteral: 0)
        m.faceCulling = .none
        if emissive > 0 {
            m.emissiveColor = .init(color: color)
            m.emissiveIntensity = emissive
        }
        return m
    }

    static func entity(_ mesh: MeshResource, _ material: some Material, at position: SIMD3<Float> = .zero, name: String = "") -> ModelEntity {
        let e = ModelEntity(mesh: mesh, materials: [material])
        e.position = position
        e.name = name
        return e
    }
}

extension simd_quatf {
    static func euler(x: Float = 0, y: Float = 0, z: Float = 0) -> simd_quatf {
        simd_quatf(angle: y, axis: [0, 1, 0]) * simd_quatf(angle: x, axis: [1, 0, 0]) * simd_quatf(angle: z, axis: [0, 0, 1])
    }
}

extension Float {
    static func deg(_ d: Float) -> Float { d * .pi / 180 }
}
