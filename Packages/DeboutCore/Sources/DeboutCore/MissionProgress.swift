import Foundation

/// État de progression d'une mission. `isValidated` ne peut passer à `true`
/// que via `markValidated(by:)`, appelé par un validateur réel — jamais par l'UI.
public struct MissionProgress: Codable, Hashable, Sendable {
    public enum Validator: String, Codable, Sendable {
        case proximitySensor, bodyPose, pedometer, visionFeaturePrint, qrPayload, arithmetic, accelerometer, barcodePayload, memorySequence
    }

    public let mission: MissionConfig
    public private(set) var current: Int = 0
    public private(set) var isValidated = false
    public private(set) var validatedBy: Validator?
    public private(set) var startedAt: Date
    public private(set) var completedAt: Date?

    public init(mission: MissionConfig, startedAt: Date = Date()) {
        self.mission = mission
        self.startedAt = startedAt
    }

    public var target: Int { mission.target }
    public var fraction: Double { min(1, Double(current) / Double(max(1, target))) }

    /// Met à jour le compteur (jamais au-delà de la cible, jamais à la baisse).
    public mutating func update(current value: Int) {
        guard !isValidated else { return }
        current = min(target, max(current, value))
    }

    /// Validation finale : exige que la cible soit atteinte.
    @discardableResult
    public mutating func markValidated(by validator: Validator, at date: Date = Date()) -> Bool {
        guard !isValidated else { return true }
        guard current >= target else { return false }
        isValidated = true
        validatedBy = validator
        completedAt = date
        return true
    }

    /// Pour les missions binaires (photo, QR) : la cible vaut 1.
    @discardableResult
    public mutating func completeBinary(by validator: Validator, at date: Date = Date()) -> Bool {
        update(current: target)
        return markValidated(by: validator, at: date)
    }

    public var duration: TimeInterval? { completedAt.map { $0.timeIntervalSince(startedAt) } }
}
