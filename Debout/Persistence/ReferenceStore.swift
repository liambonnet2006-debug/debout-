import Foundation
import UIKit
import DeboutCore

/// Références des missions « préparées » : photos de référence (lit fait, objet)
/// et secrets des QR codes. Stockées localement, protégées par iOS.
struct MissionReference: Codable, Identifiable, Hashable {
    enum Kind: String, Codable { case photo, qr, barcode }
    var id: String
    var kind: Kind
    var missionKind: MissionKind
    var name: String
    /// Pour un QR : contenu secret attendu. Pour un code-barres : valeur scannée attendue.
    var payload: String?
    var createdAt: Date
}

@MainActor
@Observable
final class ReferenceStore {
    private(set) var references: [MissionReference] = []
    @ObservationIgnored private let dir: URL
    @ObservationIgnored private var indexURL: URL { dir.appendingPathComponent("index.json") }

    init(dir: URL = AppConfig.sharedContainer.appendingPathComponent("references", isDirectory: true)) {
        self.dir = dir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: indexURL),
           let refs = try? JSONDecoder.debout.decode([MissionReference].self, from: data) {
            references = refs
        }
    }

    func reference(_ id: String?) -> MissionReference? {
        guard let id else { return nil }
        return references.first { $0.id == id }
    }

    /// Référence à utiliser pour une mission : celle désignée, sinon la plus récente du même type.
    /// (Une mission imposée par un ami n'a pas de référence sur ce téléphone.)
    func resolve(for mission: MissionConfig) -> MissionReference? {
        reference(mission.referenceID) ?? references.filter { $0.missionKind == mission.kind }.max { $0.createdAt < $1.createdAt }
    }

    func references(for kind: MissionKind) -> [MissionReference] { references.filter { $0.missionKind == kind } }

    func addPhoto(_ image: UIImage, missionKind: MissionKind, name: String) throws -> MissionReference {
        let ref = MissionReference(id: UUID().uuidString, kind: .photo, missionKind: missionKind, name: name, payload: nil, createdAt: Date())
        guard let data = image.jpegData(compressionQuality: 0.85) else { throw CocoaError(.fileWriteUnknown) }
        try data.write(to: imageURL(ref.id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        references.append(ref)
        persist()
        return ref
    }

    func addQRCode(name: String) -> MissionReference {
        // Secret aléatoire : impossible à deviner, donc impossible à scanner depuis une autre source.
        let secret = "debout://qr/\(UUID().uuidString)-\(UUID().uuidString.prefix(8))"
        let ref = MissionReference(id: UUID().uuidString, kind: .qr, missionKind: .qrCode, name: name, payload: secret, createdAt: Date())
        references.append(ref)
        persist()
        return ref
    }

    /// Code-barres d'un produit de la maison (scanné une première fois pour servir de référence).
    func addBarcode(_ payload: String, name: String) -> MissionReference {
        let ref = MissionReference(id: UUID().uuidString, kind: .barcode, missionKind: .barcode, name: name, payload: payload, createdAt: Date())
        references.append(ref)
        persist()
        return ref
    }

    func image(for ref: MissionReference) -> UIImage? {
        guard ref.kind == .photo, let data = try? Data(contentsOf: imageURL(ref.id)) else { return nil }
        return UIImage(data: data)
    }

    func delete(_ ref: MissionReference) {
        try? FileManager.default.removeItem(at: imageURL(ref.id))
        references.removeAll { $0.id == ref.id }
        persist()
    }

    private func imageURL(_ id: String) -> URL { dir.appendingPathComponent("\(id).jpg") }

    private func persist() {
        if let data = try? JSONEncoder.debout.encode(references) {
            try? data.write(to: indexURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }
}
