import Foundation

// Compteurs de répétitions purs (sans capteurs) : les services iOS leur
// envoient les mesures brutes. Toute la logique de validation est ici et testée.

/// Compte les secousses : un pic d'accélération au-dessus de `threshold` (en g),
/// puis retour sous `releaseThreshold`, avec un intervalle minimal entre deux secousses.
public struct ShakeCounter: Sendable {
    public let threshold: Double
    public let releaseThreshold: Double
    public let minInterval: TimeInterval
    public private(set) var count = 0
    private var armed = true
    private var lastShake: TimeInterval = -.infinity

    public init(threshold: Double = 2.2, releaseThreshold: Double = 1.4, minInterval: TimeInterval = 0.12) {
        self.threshold = threshold
        self.releaseThreshold = releaseThreshold
        self.minInterval = minInterval
    }

    /// - Parameters:
    ///   - magnitude: norme de l'accélération utilisateur + gravité, en g.
    ///   - time: horodatage en secondes.
    /// - Returns: `true` si une nouvelle secousse vient d'être comptée.
    @discardableResult
    public mutating func add(magnitude: Double, at time: TimeInterval) -> Bool {
        if armed, magnitude >= threshold, time - lastShake >= minInterval {
            count += 1
            armed = false
            lastShake = time
            return true
        }
        if !armed, magnitude <= releaseThreshold { armed = true }
        return false
    }
}

/// Compte des répétitions sur un signal scalaire avec hystérésis :
/// le signal doit descendre sous `downThreshold` puis remonter au-dessus de `upThreshold`.
/// Utilisé pour les squats (angle du genou en degrés).
public struct ThresholdRepCounter: Sendable {
    public enum Phase: Sendable { case up, down }

    public let downThreshold: Double
    public let upThreshold: Double
    public let minRepDuration: TimeInterval
    public private(set) var count = 0
    public private(set) var phase: Phase = .up
    private var downSince: TimeInterval = 0
    private var lastRep: TimeInterval = -.infinity

    public init(downThreshold: Double, upThreshold: Double, minRepDuration: TimeInterval = 0.5) {
        precondition(downThreshold < upThreshold, "downThreshold doit être < upThreshold")
        self.downThreshold = downThreshold
        self.upThreshold = upThreshold
        self.minRepDuration = minRepDuration
    }

    /// Squat : genou fléchi < 110°, tendu > 155°.
    public static func squats() -> ThresholdRepCounter {
        ThresholdRepCounter(downThreshold: 110, upThreshold: 155, minRepDuration: 0.6)
    }

    @discardableResult
    public mutating func add(_ value: Double, at time: TimeInterval) -> Bool {
        switch phase {
        case .up:
            if value <= downThreshold {
                phase = .down
                downSince = time
            }
        case .down:
            if value >= upThreshold {
                phase = .up
                if time - lastRep >= minRepDuration {
                    count += 1
                    lastRep = time
                    return true
                }
            }
        }
        return false
    }
}

/// Pompes via capteur de proximité : téléphone posé au sol sous le visage.
/// Une pompe = passage « proche » tenu au moins `minNearDuration`, puis « loin »,
/// avec au moins `minInterval` entre deux pompes (anti-tapotement).
public struct ProximityRepCounter: Sendable {
    public let minNearDuration: TimeInterval
    public let minInterval: TimeInterval
    public private(set) var count = 0
    private var nearSince: TimeInterval?
    private var lastRep: TimeInterval = -.infinity

    public init(minNearDuration: TimeInterval = 0.15, minInterval: TimeInterval = 0.7) {
        self.minNearDuration = minNearDuration
        self.minInterval = minInterval
    }

    @discardableResult
    public mutating func add(isNear: Bool, at time: TimeInterval) -> Bool {
        if isNear {
            if nearSince == nil { nearSince = time }
            return false
        }
        defer { nearSince = nil }
        guard let since = nearSince, time - since >= minNearDuration, time - lastRep >= minInterval else { return false }
        count += 1
        lastRep = time
        return true
    }
}

/// Progression de pas : seuls les pas comptés depuis le début de la mission comptent.
public struct StepGoalTracker: Sendable {
    public let goal: Int
    public private(set) var steps = 0

    public init(goal: Int) { self.goal = max(1, goal) }

    /// `cumulativeSteps` = nombre de pas depuis le début de la mission (CMPedometer).
    /// Les valeurs ne peuvent jamais diminuer.
    public mutating func update(cumulativeSteps: Int) {
        steps = max(steps, max(0, cumulativeSteps))
    }

    public var isReached: Bool { steps >= goal }
}

// MARK: - Géométrie

public struct Point2D: Hashable, Sendable {
    public var x: Double
    public var y: Double
    public init(x: Double, y: Double) { self.x = x; self.y = y }
}

public enum Geometry {
    /// Angle ABC en degrés (sommet en B), dans [0, 180].
    public static func angle(_ a: Point2D, _ b: Point2D, _ c: Point2D) -> Double? {
        let v1 = (a.x - b.x, a.y - b.y)
        let v2 = (c.x - b.x, c.y - b.y)
        let n1 = (v1.0 * v1.0 + v1.1 * v1.1).squareRoot()
        let n2 = (v2.0 * v2.0 + v2.1 * v2.1).squareRoot()
        guard n1 > 1e-9, n2 > 1e-9 else { return nil }
        let cosine = max(-1, min(1, (v1.0 * v2.0 + v1.1 * v2.1) / (n1 * n2)))
        return acos(cosine) * 180 / .pi
    }
}

// MARK: - Similarité d'image

public enum PhotoMatch {
    /// Distance de « feature print » Vision en dessous de laquelle deux photos
    /// sont considérées comme montrant la même scène. Valeur empirique,
    /// réglable dans les paramètres.
    public static let defaultThreshold: Float = 0.55

    public static func isMatch(distance: Float, threshold: Float = defaultThreshold) -> Bool {
        distance.isFinite && distance >= 0 && distance <= threshold
    }

    /// Score 0…1 affiché à l'utilisateur.
    public static func similarity(distance: Float, threshold: Float = defaultThreshold) -> Double {
        guard distance.isFinite else { return 0 }
        return Double(max(0, min(1, 1 - distance / (threshold * 2))))
    }
}
