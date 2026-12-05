import Foundation

/// Una altura en un procedimiento.
public enum Altitude: Hashable, Sendable {
    case feet(Int)
    case flightLevel(Int)

    /// La altura en pies (un nivel de vuelo FL180 son 18.000 ft).
    public var feet: Int {
        switch self {
        case .feet(let value): return value
        case .flightLevel(let level): return level * 100
        }
    }

    /// "FL180" → nivel 180, "04000" → 4.000 ft, vacío → `nil`.
    static func parse(_ text: Substring) -> Altitude? {
        if text.hasPrefix("FL"), let level = Int(text.dropFirst(2)) { return .flightLevel(level) }
        if let feet = Int(text) { return .feet(feet) }
        return nil
    }
}

/// Restricción de altura de un tramo, según ARINC 424 5.29.
public enum AltitudeConstraint: Hashable, Sendable {
    case at(Altitude)
    case atOrAbove(Altitude)
    case atOrBelow(Altitude)
    case between(lower: Altitude, upper: Altitude)
    /// Otros códigos (senda de planeo, escalones de aproximación) que se interpretan más adelante.
    case other(code: String, first: Altitude?, second: Altitude?)
}

/// Un tramo de un procedimiento (SID, STAR o aproximación).
public struct ProcedureLeg: Hashable, Sendable {
    /// Orden dentro del procedimiento y la transición (010, 020…).
    public var sequence: Int
    /// Tipo de ruta ARINC 424 5.7. Su significado depende de si es SID, STAR o aproximación.
    public var routeType: String
    /// Transición: una pista ("RW13"), "ALL", o el nombre de una transición en ruta.
    public var transition: String
    /// Punto del tramo, si tiene. Los tramos "hasta una altura" (VA, CA) no tienen punto.
    public var fix: String?
    public var fixRegion: String?
    /// Código de trayectoria y terminación ARINC 424 (IF, TF, CF, DF, VA, CA, RF…).
    public var pathTerminator: String
    /// Descripción del punto ARINC 424 5.17 (4 letras), por ejemplo "E  F" para punto de aproximación final.
    public var waypointDescription: String
    public var turnDirection: String?
    public var recommendedNavaid: String?
    /// Rumbo magnético en grados.
    public var magneticCourse: Double?
    /// Distancia o tiempo del tramo, tal como viene en el archivo.
    public var distanceOrTime: String?
    public var altitude: AltitudeConstraint?
    /// Velocidad máxima en nudos, si el tramo la tiene.
    public var speedLimit: Int?
    /// Ángulo vertical en grados (negativo en descenso).
    public var verticalAngle: Double?
    /// Altitud de transición en pies, si el tramo la publica (suele venir en el primero).
    public var transitionAltitudeFt: Int?

    public init(sequence: Int, routeType: String, transition: String, fix: String?, fixRegion: String?, pathTerminator: String, waypointDescription: String, turnDirection: String?, recommendedNavaid: String?, magneticCourse: Double?, distanceOrTime: String?, altitude: AltitudeConstraint?, speedLimit: Int?, verticalAngle: Double?, transitionAltitudeFt: Int? = nil) {
        self.sequence = sequence
        self.routeType = routeType
        self.transition = transition
        self.fix = fix
        self.fixRegion = fixRegion
        self.pathTerminator = pathTerminator
        self.waypointDescription = waypointDescription
        self.turnDirection = turnDirection
        self.recommendedNavaid = recommendedNavaid
        self.magneticCourse = magneticCourse
        self.distanceOrTime = distanceOrTime
        self.altitude = altitude
        self.speedLimit = speedLimit
        self.verticalAngle = verticalAngle
        self.transitionAltitudeFt = transitionAltitudeFt
    }
}

public struct Procedure: Hashable, Sendable {
    public enum Kind: String, Sendable {
        case sid = "SID"
        case star = "STAR"
        case approach = "APPCH"
    }

    public var kind: Kind
    /// Nombre del procedimiento, por ejemplo "ATB1A" o "I13" para un ILS a la pista 13.
    public var ident: String
    /// Todos los tramos, en el orden del archivo.
    public var legs: [ProcedureLeg]

    public init(kind: Kind, ident: String, legs: [ProcedureLeg]) {
        self.kind = kind
        self.ident = ident
        self.legs = legs
    }

    /// Transiciones en el orden en que aparecen.
    public var transitions: [String] {
        var seen = Set<String>()
        return legs.compactMap { seen.insert($0.transition).inserted ? $0.transition : nil }
    }

    /// Transiciones que nombran una pista ("RW13", "RW13B", "ALL").
    public var runwayTransitions: [String] {
        transitions.filter { $0.hasPrefix("RW") || $0 == "ALL" }
    }

    public func legs(forTransition transition: String) -> [ProcedureLeg] {
        legs.filter { $0.transition == transition }
    }
}

/// Datos de una pista del registro RWY.
public struct RunwayInfo: Hashable, Sendable {
    /// Identificador con prefijo, por ejemplo "RW13".
    public var ident: String
    public var threshold: Coordinate?
    public var thresholdElevationFt: Int?
    /// Identificador del ILS o GLS de la pista, si tiene.
    public var landingSystemIdent: String?
    public var landingSystemCategory: String?

    public init(ident: String, threshold: Coordinate?, thresholdElevationFt: Int?, landingSystemIdent: String?, landingSystemCategory: String?) {
        self.ident = ident
        self.threshold = threshold
        self.thresholdElevationFt = thresholdElevationFt
        self.landingSystemIdent = landingSystemIdent
        self.landingSystemCategory = landingSystemCategory
    }

    /// El número de pista sin prefijo, por ejemplo "13".
    public var number: String { ident.hasPrefix("RW") ? String(ident.dropFirst(2)) : ident }
}

/// Todo lo que trae un archivo `CIFP/<ICAO>.dat`.
public struct AirportProcedures: Sendable {
    public var icao: String
    public var sids: [Procedure]
    public var stars: [Procedure]
    public var approaches: [Procedure]
    public var runways: [RunwayInfo]
    /// Líneas que no se pudieron leer, hasta 50.
    public var skippedLines: [Int]
    public var skippedCount: Int

    public init(icao: String, sids: [Procedure], stars: [Procedure], approaches: [Procedure], runways: [RunwayInfo], skippedLines: [Int] = [], skippedCount: Int = 0) {
        self.icao = icao
        self.sids = sids
        self.stars = stars
        self.approaches = approaches
        self.runways = runways
        self.skippedLines = skippedLines
        self.skippedCount = skippedCount
    }

    /// Altitud de transición del aeropuerto (en Argentina, 3.000 ft): la más repetida en salidas y llegadas.
    public var transitionAltitudeFt: Int? {
        var count: [Int: Int] = [:]
        for p in sids + stars + approaches { for leg in p.legs { if let ta = leg.transitionAltitudeFt, ta > 0 { count[ta, default: 0] += 1 } } }
        return count.max { ($0.value, -$0.key) < ($1.value, -$1.key) }?.key
    }
}

/// Lector de los archivos de procedimientos `CIFP/<ICAO>.dat` (formato XP CIFP1101 a 1250).
///
/// Cada línea empieza con un código (SID, STAR, APPCH, RWY, PRDAT) seguido de ":".
/// Los campos van separados por comas, los grupos opcionales por ";" y la línea termina en ";".
/// Los procedimientos de helicóptero (HSID, HSTAR, HAPPCH) se ignoran por ahora.
public enum CIFPParser {
    public static func parse(_ data: Data, icao: String) -> AirportProcedures {
        var legsByProcedure: [Procedure.Kind: [String: [ProcedureLeg]]] = [:]
        var order: [Procedure.Kind: [String]] = [:]
        var runways: [RunwayInfo] = []
        var skipped: [Int] = []
        var skippedCount = 0

        func skip(_ number: Int) {
            skippedCount += 1
            if skipped.count < 50 { skipped.append(number) }
        }

        TextLines.forEach(in: data) { number, line in
            guard let colon = line.firstIndex(of: ":") else {
                if !line.allSatisfy({ $0 == " " }) { skip(number) }
                return true
            }
            let code = line[..<colon]
            let fields = splitFields(line[line.index(after: colon)...])

            switch code {
            case "SID", "STAR", "APPCH":
                let kind = Procedure.Kind(rawValue: String(code))!
                guard let (ident, leg) = parseLeg(fields) else { skip(number); return true }
                if legsByProcedure[kind, default: [:]][ident] == nil {
                    order[kind, default: []].append(ident)
                }
                legsByProcedure[kind, default: [:]][ident, default: []].append(leg)
            case "RWY":
                guard let runway = parseRunway(fields) else { skip(number); return true }
                runways.append(runway)
            case "PRDAT", "HSID", "HSTAR", "HAPPCH", "HPRDAT":
                break
            default:
                skip(number)
            }
            return true
        }

        func procedures(_ kind: Procedure.Kind) -> [Procedure] {
            (order[kind] ?? []).map { Procedure(kind: kind, ident: $0, legs: legsByProcedure[kind]?[$0] ?? []) }
        }

        return AirportProcedures(
            icao: icao,
            sids: procedures(.sid),
            stars: procedures(.star),
            approaches: procedures(.approach),
            runways: runways,
            skippedLines: skipped,
            skippedCount: skippedCount
        )
    }

    public static func parse(contentsOf url: URL) throws -> AirportProcedures {
        let icao = url.deletingPathExtension().lastPathComponent.uppercased()
        return parse(try TextLines.read(url), icao: icao)
    }

    /// Quita el ";" final, trata los ";" internos como separadores de campo y recorta espacios.
    static func splitFields(_ payload: Substring) -> [Substring] {
        var body = payload
        while let last = body.last, last == ";" || last == " " { body = body.dropLast() }
        return body
            .split(separator: ",", omittingEmptySubsequences: false)
            .flatMap { $0.split(separator: ";", omittingEmptySubsequences: false) }
            .map { $0.trimmingSpaces() }
    }

    static func parseLeg(_ f: [Substring]) -> (String, ProcedureLeg)? {
        guard f.count >= 12, let sequence = Int(f[0]), !f[2].isEmpty, !f[11].isEmpty else { return nil }

        func field(_ index: Int) -> Substring? {
            guard index < f.count, !f[index].isEmpty else { return nil }
            return f[index]
        }

        let first = field(23).flatMap(Altitude.parse)
        let second = field(24).flatMap(Altitude.parse)
        let leg = ProcedureLeg(
            sequence: sequence,
            routeType: String(f[1]),
            transition: String(f[3]),
            fix: field(4).map(String.init),
            fixRegion: field(5).map(String.init),
            pathTerminator: String(f[11]),
            waypointDescription: String(f[8]),
            turnDirection: field(9).map(String.init),
            recommendedNavaid: field(13).map(String.init),
            magneticCourse: field(20).flatMap { Double($0) }.map { $0 / 10 },
            distanceOrTime: field(21).map(String.init),
            altitude: constraint(code: field(22).map(String.init) ?? "", first: first, second: second),
            speedLimit: field(27).flatMap { Int($0) },
            verticalAngle: field(28).flatMap { Double($0) }.map { $0 / 100 },
            transitionAltitudeFt: field(25).flatMap { Int($0) }
        )
        return (String(f[2]), leg)
    }

    /// ARINC 424 5.29: "+" igual o arriba, "-" igual o abajo, "@" o vacío exacta,
    /// "B" entre la segunda (abajo) y la primera (arriba).
    static func constraint(code: String, first: Altitude?, second: Altitude?) -> AltitudeConstraint? {
        guard let first else { return nil }
        switch code {
        case "", "@": return .at(first)
        case "+": return .atOrAbove(first)
        case "-": return .atOrBelow(first)
        case "B":
            guard let second else { return .atOrBelow(first) }
            return .between(lower: second, upper: first)
        default: return .other(code: code, first: first, second: second)
        }
    }

    static func parseRunway(_ f: [Substring]) -> RunwayInfo? {
        guard let ident = f.first, ident.hasPrefix("RW") else { return nil }
        func field(_ index: Int) -> Substring? {
            guard index < f.count, !f[index].isEmpty else { return nil }
            return f[index]
        }
        var threshold: Coordinate?
        if let lat = field(8).flatMap(parseARINCLatitude), let lon = field(9).flatMap(parseARINCLongitude) {
            threshold = Coordinate(latitude: lat, longitude: lon)
        }
        return RunwayInfo(
            ident: String(ident),
            threshold: threshold,
            thresholdElevationFt: field(3).flatMap { Int($0) },
            landingSystemIdent: field(5).map(String.init),
            landingSystemCategory: field(6).map(String.init)
        )
    }

    /// "S34333260" → 34°33'32.60" S → -34.5590…
    static func parseARINCLatitude(_ text: Substring) -> Double? {
        parseARINCAngle(text, degreeDigits: 2, positive: "N", negative: "S")
    }

    /// "W058245310" → 58°24'53.10" O → -58.4147…
    static func parseARINCLongitude(_ text: Substring) -> Double? {
        parseARINCAngle(text, degreeDigits: 3, positive: "E", negative: "W")
    }

    private static func parseARINCAngle(_ text: Substring, degreeDigits: Int, positive: Character, negative: Character) -> Double? {
        guard let hemisphere = text.first, hemisphere == positive || hemisphere == negative else { return nil }
        let digits = text.dropFirst()
        guard digits.count == degreeDigits + 6, digits.allSatisfy(\.isNumber) else { return nil }
        let degrees = Double(digits.prefix(degreeDigits))!
        let minutes = Double(digits.dropFirst(degreeDigits).prefix(2))!
        let hundredthsOfSecond = Double(digits.suffix(4))!
        let value = degrees + minutes / 60 + hundredthsOfSecond / 100 / 3600
        return hemisphere == negative ? -value : value
    }
}

extension Substring {
    func trimmingSpaces() -> Substring {
        var result = self
        while result.first == " " { result = result.dropFirst() }
        while result.last == " " { result = result.dropLast() }
        return result
    }
}
