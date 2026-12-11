import Foundation

public enum MathDifficulty: String, Codable, CaseIterable, Identifiable, Sendable {
    case easy, medium, hard
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .easy: "Facile"
        case .medium: "Moyen"
        case .hard: "Difficile"
        }
    }
}

public struct MathProblem: Hashable, Sendable {
    public let text: String
    public let answer: Int

    public func check(_ input: String) -> Bool {
        let cleaned = input.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "−", with: "-")
        return Int(cleaned) == answer
    }
}

/// Générateur déterministe (SplitMix64) : testable, et permet de rejouer la même série.
public struct SeededGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64
    public init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

public enum MathProblemFactory {
    public static func make<G: RandomNumberGenerator>(_ difficulty: MathDifficulty, using rng: inout G) -> MathProblem {
        switch difficulty {
        case .easy:
            let a = Int.random(in: 10...49, using: &rng)
            let b = Int.random(in: 10...49, using: &rng)
            return MathProblem(text: "\(a) + \(b)", answer: a + b)
        case .medium:
            let a = Int.random(in: 6...14, using: &rng)
            let b = Int.random(in: 3...9, using: &rng)
            let c = Int.random(in: 10...60, using: &rng)
            return MathProblem(text: "\(a) × \(b) + \(c)", answer: a * b + c)
        case .hard:
            let a = Int.random(in: 12...29, using: &rng)
            let b = Int.random(in: 11...19, using: &rng)
            let c = Int.random(in: 20...99, using: &rng)
            return MathProblem(text: "\(a) × \(b) − \(c)", answer: a * b - c)
        }
    }

    public static func series(count: Int, difficulty: MathDifficulty, seed: UInt64) -> [MathProblem] {
        var rng = SeededGenerator(seed: seed)
        return (0..<max(1, count)).map { _ in make(difficulty, using: &rng) }
    }
}
