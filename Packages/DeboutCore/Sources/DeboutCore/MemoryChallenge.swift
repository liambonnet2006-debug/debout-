import Foundation

/// Mission « Mémoire » : reproduire une séquence de cases allumées sur une grille 3×3.
/// Chaque séquence réussie allonge la suivante d'une case ; une erreur fait
/// recommencer la même séquence (pas de progression gratuite).
public struct MemoryChallenge: Sendable {
    public static let gridSize = 9

    public let rounds: Int
    public let startLength: Int
    private var rng: SeededGenerator

    public private(set) var completedRounds = 0
    public private(set) var sequence: [Int] = []
    public private(set) var input: [Int] = []
    public private(set) var mistakes = 0

    public init(rounds: Int, difficulty: MathDifficulty = .medium, seed: UInt64) {
        self.rounds = max(1, rounds)
        self.startLength = switch difficulty { case .easy: 3; case .medium: 4; case .hard: 5 }
        self.rng = SeededGenerator(seed: seed)
        sequence = makeSequence(length: startLength)
    }

    public var isFinished: Bool { completedRounds >= rounds }
    public var currentLength: Int { sequence.count }

    public enum TapResult: Equatable, Sendable { case correct, sequenceDone, mistake, finished }

    public mutating func tap(_ cell: Int) -> TapResult {
        guard !isFinished else { return .finished }
        guard sequence.indices.contains(input.count), sequence[input.count] == cell else {
            mistakes += 1
            input = []
            return .mistake
        }
        input.append(cell)
        guard input.count == sequence.count else { return .correct }
        completedRounds += 1
        input = []
        if isFinished { return .finished }
        sequence = makeSequence(length: startLength + completedRounds)
        return .sequenceDone
    }

    /// Pas deux fois la même case d'affilée (illisible à l'écran).
    private mutating func makeSequence(length: Int) -> [Int] {
        var out: [Int] = []
        while out.count < length {
            let c = Int.random(in: 0..<Self.gridSize, using: &rng)
            if c != out.last { out.append(c) }
        }
        return out
    }
}
