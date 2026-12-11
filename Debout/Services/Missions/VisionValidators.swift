import Foundation
import Vision
import UIKit
import AVFoundation
import CoreImage
import DeboutCore

/// Squats : détection de la posture (Vision) → angle hanche-genou-cheville → compteur à hystérésis.
/// Le téléphone doit être posé à ~2 m, le corps entier visible.
final class SquatPoseAnalyzer: @unchecked Sendable {
    private var counter = ThresholdRepCounter.squats()
    private let request = VNDetectHumanBodyPoseRequest()
    private var busy = false

    /// Appelé sur la file principale.
    var onUpdate: ((_ count: Int, _ kneeAngle: Double?, _ bodyVisible: Bool) -> Void)?

    func process(_ sampleBuffer: CMSampleBuffer) {
        guard !busy, let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        busy = true
        defer { busy = false }
        let time = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: .up, options: [:])
        var angle: Double?
        if (try? handler.perform([request])) != nil, let body = request.results?.first {
            angle = Self.kneeAngle(body)
        }
        var counted = false
        if let angle { counted = counter.add(angle, at: time) }
        let count = counter.count
        let visible = angle != nil
        DispatchQueue.main.async { [weak self] in
            if counted { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
            self?.onUpdate?(count, angle, visible)
        }
    }

    /// Angle moyen des deux genoux (ou du seul genou fiable).
    static func kneeAngle(_ body: VNHumanBodyPoseObservation) -> Double? {
        guard let points = try? body.recognizedPoints(.all) else { return nil }
        func p(_ name: VNHumanBodyPoseObservation.JointName) -> Point2D? {
            guard let pt = points[name], pt.confidence > 0.3 else { return nil }
            return Point2D(x: Double(pt.location.x), y: Double(pt.location.y))
        }
        var angles: [Double] = []
        if let h = p(.leftHip), let k = p(.leftKnee), let a = p(.leftAnkle), let v = Geometry.angle(h, k, a) { angles.append(v) }
        if let h = p(.rightHip), let k = p(.rightKnee), let a = p(.rightAnkle), let v = Geometry.angle(h, k, a) { angles.append(v) }
        guard !angles.isEmpty else { return nil }
        return angles.reduce(0, +) / Double(angles.count)
    }
}

/// Compare une photo à une photo de référence (empreinte visuelle Vision).
/// Ne « comprend » pas si un lit est fait : vérifie que la scène ressemble à
/// la référence prise quand le lit était fait.
enum PhotoMatcher {
    static func featurePrint(for image: UIImage) throws -> VNFeaturePrintObservation {
        guard let cg = image.normalizedCGImage(maxDimension: 1024) else { throw CameraController.CameraError.captureFailed }
        let request = VNGenerateImageFeaturePrintRequest()
        request.revision = VNGenerateImageFeaturePrintRequestRevision2
        try VNImageRequestHandler(cgImage: cg, options: [:]).perform([request])
        guard let result = request.results?.first else { throw CameraController.CameraError.captureFailed }
        return result
    }

    static func distance(_ a: UIImage, _ b: UIImage) throws -> Float {
        let fa = try featurePrint(for: a)
        let fb = try featurePrint(for: b)
        var d: Float = 0
        try fa.computeDistance(&d, to: fb)
        return d
    }
}

extension UIImage {
    /// CGImage redressé (orientation EXIF appliquée) et réduit.
    func normalizedCGImage(maxDimension: CGFloat) -> CGImage? {
        let scale = min(1, maxDimension / max(size.width, size.height))
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }.cgImage
    }
}

/// QR code imprimable pour la mission « scanner un QR code ».
enum QRCodeGenerator {
    static func image(for payload: String, size: CGFloat = 600) -> UIImage? {
        guard let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(Data(payload.utf8), forKey: "inputMessage")
        filter.setValue("H", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scale = size / output.extent.width
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cg = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
