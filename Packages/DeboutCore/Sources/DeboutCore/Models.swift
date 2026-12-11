import Foundation

// MARK: - Jours

/// Jour de la semaine, numéroté comme `Calendar` (1 = dimanche … 7 = samedi).
public enum Weekday: Int, Codable, CaseIterable, Hashable, Comparable, Sendable {
    case sunday = 1, monday, tuesday, wednesday, thursday, friday, saturday

    /// Ordre d'affichage « à la française » : lundi en premier.
    public static let displayOrder: [Weekday] = [.monday, .tuesday, .wednesday, .thursday, .friday, .saturday, .sunday]
    public static let weekdays: Set<Weekday> = [.monday, .tuesday, .wednesday, .thursday, .friday]
    public static let weekend: Set<Weekday> = [.saturday, .sunday]

    public var shortLabel: String {
        switch self {
        case .monday: "L"
        case .tuesday: "M"
        case .wednesday: "M"
        case .thursday: "J"
        case .friday: "V"
        case .saturday: "S"
        case .sunday: "D"
        }
    }

    public var label: String {
        switch self {
        case .monday: "Lun"
        case .tuesday: "Mar"
        case .wednesday: "Mer"
        case .thursday: "Jeu"
        case .friday: "Ven"
        case .saturday: "Sam"
        case .sunday: "Dim"
        }
    }

    public static func < (lhs: Weekday, rhs: Weekday) -> Bool {
        displayOrder.firstIndex(of: lhs)! < displayOrder.firstIndex(of: rhs)!
    }

    /// Résumé lisible d'un ensemble de jours.
    public static func summary(_ days: Set<Weekday>) -> String {
        if days.isEmpty { return "Une fois" }
        if days.count == 7 { return "Tous les jours" }
        if days == weekdays { return "En semaine" }
        if days == weekend { return "Le week-end" }
        return days.sorted().map(\.label).joined(separator: " ")
    }
}

// MARK: - Sonneries

public enum AlarmSound: String, Codable, CaseIterable, Identifiable, Sendable {
    case aurore, clairon, digital, pulse, system

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .aurore: "Aurore"
        case .clairon: "Clairon"
        case .digital: "Digital"
        case .pulse: "Pulse"
        case .system: "Système"
        }
    }

    /// Nom du fichier embarqué dans le bundle (nil = son système par défaut).
    public var fileName: String? {
        self == .system ? nil : "\(rawValue).wav"
    }
}

// MARK: - Missions

public enum MissionKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case pushups, squats, steps, bedPhoto, objectPhoto, qrCode, math, shake, memory, barcode

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .pushups: "Pompes"
        case .squats: "Squats"
        case .steps: "Marche"
        case .bedPhoto: "Faire son lit"
        case .objectPhoto: "Photo d'un objet"
        case .qrCode: "Scanner un QR code"
        case .math: "Calcul mental"
        case .shake: "Secouer le téléphone"
        case .memory: "Mémoire"
        case .barcode: "Scanner un code-barres"
        }
    }

    public var symbol: String {
        switch self {
        case .pushups: "figure.strengthtraining.traditional"
        case .squats: "figure.cross.training"
        case .steps: "figure.walk"
        case .bedPhoto: "bed.double.fill"
        case .objectPhoto: "camera.viewfinder"
        case .qrCode: "qrcode.viewfinder"
        case .math: "function"
        case .shake: "iphone.radiowaves.left.and.right"
        case .memory: "square.grid.3x3.fill"
        case .barcode: "barcode.viewfinder"
        }
    }

    /// Unité affichée pour la progression.
    public var unit: String {
        switch self {
        case .pushups: "pompes"
        case .squats: "squats"
        case .steps: "pas"
        case .math: "calculs"
        case .shake: "secousses"
        case .memory: "séquences"
        case .bedPhoto, .objectPhoto, .qrCode, .barcode: ""
        }
    }

    /// Valeurs proposées dans l'éditeur.
    public var targetOptions: [Int] {
        switch self {
        case .pushups: [10, 20, 30]
        case .squats: [10, 20, 30, 50]
        case .steps: [500, 1000]
        case .math: [3, 5, 10]
        case .shake: [30, 60, 100]
        case .memory: [3, 5, 7]
        case .bedPhoto, .objectPhoto, .qrCode, .barcode: [1]
        }
    }

    public var defaultTarget: Int { targetOptions.first ?? 1 }

    /// Une mission « référence » nécessite une préparation préalable
    /// (photo de référence ou QR code imprimé).
    public var needsReference: Bool {
        switch self {
        case .bedPhoto, .objectPhoto, .qrCode, .barcode: true
        default: false
        }
    }

    /// Comment la mission est réellement validée. Affiché à l'utilisateur,
    /// pour ne jamais laisser croire à une validation qui n'existe pas.
    public var validationDescription: String {
        switch self {
        case .pushups: "Capteur de proximité : chaque fois que ton visage s'approche du téléphone posé au sol, une pompe est comptée."
        case .squats: "Caméra + Vision : la posture du corps est analysée et une répétition est comptée à chaque flexion complète des genoux."
        case .steps: "Podomètre (CoreMotion) : seuls les pas comptés après le début de la mission sont pris en compte."
        case .bedPhoto: "Photo comparée par Vision à ta photo de référence du lit fait. La similarité doit dépasser le seuil."
        case .objectPhoto: "Photo comparée par Vision à la photo de référence de l'objet choisi."
        case .qrCode: "Le QR code scanné doit correspondre exactement au code secret généré par l'app."
        case .math: "Les réponses sont vérifiées automatiquement."
        case .shake: "Accéléromètre : chaque pic au-delà de 2,2 g compte comme une secousse."
        case .memory: "La séquence de cases à reproduire est générée au hasard ; une erreur fait recommencer la séquence."
        case .barcode: "Le code-barres scanné doit être identique à celui enregistré (par ex. ton dentifrice ou ta boîte de café)."
        }
    }

    /// Catégorie, pour organiser le choix des missions.
    public var category: MissionCategory {
        switch self {
        case .pushups, .squats, .shake: .physical
        case .math, .memory: .brain
        case .steps, .qrCode, .barcode, .bedPhoto, .objectPhoto: .moving
        }
    }

    /// Fiabilité de la validation, affichée honnêtement à l'utilisateur.
    public var reliability: ValidationReliability {
        switch self {
        case .qrCode, .barcode, .math, .memory: .strong
        case .steps, .squats, .bedPhoto, .objectPhoto: .medium
        case .pushups, .shake: .weak
        }
    }

    /// Faille connue de la validation (nil si la validation est robuste).
    public var knownLimitation: String? {
        switch self {
        case .pushups: "Le capteur de proximité ne voit pas ton corps : une main passée devant l'écran compte aussi."
        case .shake: "On peut secouer le téléphone sans sortir du lit."
        case .steps: "Le podomètre peut être trompé en agitant le téléphone de façon régulière."
        case .squats: "Vision peut se tromper dans le noir ou si le corps n'est pas entièrement visible."
        case .bedPhoto, .objectPhoto: "Une photo de la photo de référence (sur un autre écran) peut passer le contrôle."
        case .qrCode: "Une photo du QR code gardée près du lit permet de tricher : garde-le uniquement dans l'autre pièce."
        case .barcode: "Le même produit acheté en double peut être gardé près du lit."
        case .math, .memory: nil
        }
    }

    /// Niveaux de difficulté proposés (cible associée à chaque niveau).
    public func target(for level: MissionLevel) -> Int {
        let o = targetOptions
        switch level {
        case .easy: return o.first ?? 1
        case .normal: return o.count > 1 ? o[1] : (o.first ?? 1)
        case .hard: return o.last ?? 1
        }
    }
}

public enum MissionCategory: String, CaseIterable, Identifiable, Sendable {
    case physical, brain, moving
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .physical: "Physique"
        case .brain: "Réflexion"
        case .moving: "Se déplacer"
        }
    }
    public var kinds: [MissionKind] { MissionKind.allCases.filter { $0.category == self } }
}

public enum ValidationReliability: Int, Comparable, Sendable {
    case weak = 0, medium, strong
    public static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    public var title: String {
        switch self {
        case .weak: "Validation contournable"
        case .medium: "Validation fiable en conditions normales"
        case .strong: "Validation robuste"
        }
    }
}

/// Niveau de difficulté générique d'une mission.
public enum MissionLevel: String, CaseIterable, Identifiable, Sendable {
    case easy, normal, hard
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .easy: "Doux"
        case .normal: "Normal"
        case .hard: "Hardcore"
        }
    }
    public var mathDifficulty: MathDifficulty {
        switch self {
        case .easy: .easy
        case .normal: .medium
        case .hard: .hard
        }
    }
}

/// Configuration d'une mission. `referenceID` pointe vers une photo de
/// référence ou un QR code stocké localement.
public struct MissionConfig: Codable, Hashable, Sendable {
    public var kind: MissionKind
    public var target: Int
    public var difficulty: MathDifficulty
    public var referenceID: String?

    public init(kind: MissionKind, target: Int? = nil, difficulty: MathDifficulty = .medium, referenceID: String? = nil) {
        self.kind = kind
        self.target = max(1, target ?? kind.defaultTarget)
        self.difficulty = difficulty
        self.referenceID = referenceID
    }

    enum CodingKeys: String, CodingKey { case kind, target, difficulty, referenceID }

    /// Décodage tolérant : seul `kind` est obligatoire (JSON venant du serveur).
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decode(MissionKind.self, forKey: .kind)
        self.init(kind: kind,
                  target: try c.decodeIfPresent(Int.self, forKey: .target),
                  difficulty: try c.decodeIfPresent(MathDifficulty.self, forKey: .difficulty) ?? .medium,
                  referenceID: try c.decodeIfPresent(String.self, forKey: .referenceID))
    }

    public static let `default` = MissionConfig(kind: .math, target: 3)

    /// Mission préréglée pour un niveau de difficulté.
    public static func preset(_ kind: MissionKind, level: MissionLevel, referenceID: String? = nil) -> MissionConfig {
        MissionConfig(kind: kind, target: kind.target(for: level), difficulty: level.mathDifficulty, referenceID: referenceID)
    }

    /// Durée minimale plausible (secondes). Miroir exact de `min_mission_seconds`
    /// côté serveur : une complétion plus rapide est rejetée (`implausible_completion`).
    public var minimumPlausibleSeconds: Double {
        switch kind {
        case .pushups: 1.0 * Double(target)
        case .squats: 1.2 * Double(target)
        case .steps: 0.33 * Double(target)
        case .shake: 0.12 * Double(target)
        case .math: 2.0 * Double(target)
        case .memory: 3.0 * Double(target)
        case .qrCode, .barcode, .bedPhoto, .objectPhoto: 5
        }
    }

    public var summary: String {
        switch kind {
        case .bedPhoto, .objectPhoto, .qrCode, .barcode: kind.title
        case .memory: "\(target) séquences à mémoriser"
        case .math: "\(target) calculs (\(difficulty.title.lowercased()))"
        default: "\(target) \(kind.unit)"
        }
    }

    /// Une mission à référence sans référence configurée ne peut pas être validée.
    public var isReady: Bool { !kind.needsReference || referenceID != nil }
}

// MARK: - Réveil

public struct WakeAlarm: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var hour: Int
    public var minute: Int
    public var weekdays: Set<Weekday>
    public var label: String
    public var sound: AlarmSound
    public var isEnabled: Bool
    public var mission: MissionConfig
    /// Compétition liée (nil = réveil solo).
    public var competitionID: UUID?
    /// Verrouiller les apps choisies jusqu'à la fin de la mission.
    public var locksApps: Bool
    public var createdAt: Date
    /// Fuseau de la compétition liée (ex. « Europe/Paris ») : l'heure du réveil
    /// est exprimée dans ce fuseau, comme sur le serveur. Nil = heure locale de l'iPhone.
    public var timeZoneID: String?

    public init(id: UUID = UUID(), hour: Int = 7, minute: Int = 0, weekdays: Set<Weekday> = Weekday.weekdays,
                label: String = "Réveil", sound: AlarmSound = .aurore, isEnabled: Bool = true,
                mission: MissionConfig = .default, competitionID: UUID? = nil, locksApps: Bool = false,
                createdAt: Date = Date(), timeZoneID: String? = nil) {
        self.id = id
        self.hour = min(max(hour, 0), 23)
        self.minute = min(max(minute, 0), 59)
        self.weekdays = weekdays
        self.label = label
        self.sound = sound
        self.isEnabled = isEnabled
        self.mission = mission
        self.competitionID = competitionID
        self.locksApps = locksApps
        self.createdAt = createdAt
        self.timeZoneID = timeZoneID
    }

    /// Fuseau de référence de l'heure du réveil.
    public var timeZone: TimeZone? { timeZoneID.flatMap(TimeZone.init(identifier:)) }

    /// Calendrier dans lequel `hour`/`minute` sont exprimés.
    public func calendar(default base: Calendar = .current) -> Calendar {
        var c = base
        if let tz = timeZone { c.timeZone = tz }
        return c
    }

    /// Horloge de compétition (nil pour un réveil solo).
    public var competitionClock: CompetitionClock? {
        guard competitionID != nil, let tz = timeZone else { return nil }
        return CompetitionClock(hour: hour, minute: minute, weekdays: weekdays, timeZone: tz)
    }

    public var timeString: String { String(format: "%02d:%02d", hour, minute) }
    public var isRepeating: Bool { !weekdays.isEmpty }
}

// MARK: - Compétition

public enum CompetitionMode: String, Codable, CaseIterable, Identifiable, Sendable {
    /// Chacun fait la mission de son propre réveil ; le premier qui termine gagne.
    case firstWins = "first_wins"
    /// La mission de la compétition est imposée à tous.
    case sameMission = "same_mission"
    /// Le créateur assigne une mission différente à chaque participant.
    case custom = "custom"

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .firstWins: "First Wins"
        case .sameMission: "Même mission"
        case .custom: "Défi personnalisé"
        }
    }

    public var subtitle: String {
        switch self {
        case .firstWins: "Chacun sa mission, le premier debout gagne."
        case .sameMission: "Tout le monde fait exactement la même mission."
        case .custom: "Une mission différente assignée à chaque joueur."
        }
    }

    public var symbol: String {
        switch self {
        case .firstWins: "flag.checkered"
        case .sameMission: "equal.circle.fill"
        case .custom: "slider.horizontal.3"
        }
    }
}

public enum ParticipantStatus: String, Codable, CaseIterable, Sendable {
    case sleeping, awake, inProgress = "in_progress", completed, failed, abandoned

    public var title: String {
        switch self {
        case .sleeping: "Dort encore"
        case .awake: "Réveillé"
        case .inProgress: "En mission"
        case .completed: "Mission validée"
        case .failed: "Échec"
        case .abandoned: "Abandon"
        }
    }

    public var isFinal: Bool { self == .completed || self == .failed || self == .abandoned }
}
