import Foundation
import CoreMotion
import UIKit
import AudioToolbox
import DeboutCore

/// Secousses via l'accéléromètre.
@MainActor
@Observable
final class ShakeValidator {
    private(set) var count = 0
    private(set) var isAvailable = CMMotionManager().isAccelerometerAvailable
    @ObservationIgnored private let manager = CMMotionManager()
    @ObservationIgnored private var counter = ShakeCounter()

    func start() {
        guard manager.isAccelerometerAvailable else { isAvailable = false; return }
        manager.accelerometerUpdateInterval = 1.0 / 60.0
        manager.startAccelerometerUpdates(to: .main) { [weak self] data, _ in
            guard let data else { return }
            let a = data.acceleration
            let magnitude = (a.x * a.x + a.y * a.y + a.z * a.z).squareRoot()
            let time = data.timestamp
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.counter.add(magnitude: magnitude, at: time) {
                    self.count = self.counter.count
                    UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                }
            }
        }
    }

    func stop() { manager.stopAccelerometerUpdates() }
}

/// Pas comptés par le coprocesseur de mouvement, uniquement depuis le début de la mission.
/// (CoreMotion plutôt que HealthKit : HealthKit reçoit les pas par lots avec plusieurs
/// minutes de retard, inutilisable pour une course au réveil.)
@MainActor
@Observable
final class StepValidator {
    private(set) var steps = 0
    private(set) var error: String?
    @ObservationIgnored private let pedometer = CMPedometer()

    var isAvailable: Bool { CMPedometer.isStepCountingAvailable() }

    func start() {
        guard isAvailable else { error = "Le comptage de pas n'est pas disponible sur cet appareil."; return }
        if CMPedometer.authorizationStatus() == .denied || CMPedometer.authorizationStatus() == .restricted {
            error = "Accès « Mouvements et forme » refusé. Active-le dans Réglages > Debout."
            return
        }
        pedometer.startUpdates(from: Date()) { [weak self] data, err in
            Task { @MainActor in
                guard let self else { return }
                if let err { self.error = err.localizedDescription; return }
                if let n = data?.numberOfSteps.intValue { self.steps = max(self.steps, n) }
            }
        }
    }

    func stop() { pedometer.stopUpdates() }
}

/// Pompes via le capteur de proximité : téléphone posé au sol, écran vers le haut,
/// sous le visage. Chaque approche du visage compte une pompe.
@MainActor
@Observable
final class PushupValidator {
    private(set) var count = 0
    private(set) var isAvailable = true
    @ObservationIgnored private var counter = ProximityRepCounter()
    @ObservationIgnored private var observer: NSObjectProtocol?

    func start() {
        let device = UIDevice.current
        device.isProximityMonitoringEnabled = true
        // Si l'activation échoue, l'appareil n'a pas de capteur utilisable.
        guard device.isProximityMonitoringEnabled else { isAvailable = false; return }
        observer = NotificationCenter.default.addObserver(forName: UIDevice.proximityStateDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.counter.add(isNear: UIDevice.current.proximityState, at: ProcessInfo.processInfo.systemUptime) {
                    self.count = self.counter.count
                    // L'écran s'éteint quand le visage est proche : un son confirme la pompe.
                    AudioServicesPlaySystemSound(1104)
                }
            }
        }
    }

    func stop() {
        UIDevice.current.isProximityMonitoringEnabled = false
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
    }
}
