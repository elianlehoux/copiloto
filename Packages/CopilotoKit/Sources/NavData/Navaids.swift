import Foundation

/// Una radioayuda de `earth_nav.dat` (formato XP1100/XP1200).
///
///     3  -31.31322  -64.20369  1572  11450  130  -3.000  CBA ENRT SA CORDOBA VOR/DME
///     4  -34.55620  -58.42319    15  10950   25  117.000 IAE SABE SA 13 ILS-cat-I
public struct Navaid: Hashable, Sendable, Codable {
    public enum Kind: Int, Sendable, Codable, CaseIterable {
        case ndb = 2
        case vor = 3
        /// Localizador de un ILS.
        case localizer = 4
        /// Localizador sin senda de planeo (LOC, LDA, SDF).
        case localizerOnly = 5
        case glideslope = 6
        case outerMarker = 7
        case middleMarker = 8
        case innerMarker = 9
        /// DME asociado a un VOR, ILS o TACAN.
        case dme = 12
        /// DME solo.
        case dmeStandalone = 13

        /// Las que se muestran como puntos propios en el mapa.
        public var isMapPoint: Bool {
            switch self {
            case .ndb, .vor, .dmeStandalone: return true
            default: return false
            }
        }
    }

    public var kind: Kind
    public var ident: String
    public var coordinate: Coordinate
    public var elevationFt: Int
    /// Frecuencia tal como viene: kHz para NDB, decenas de kHz para el resto (11450 = 114,50 MHz).
    public var frequencyRaw: Int
    public var rangeNm: Int
    /// Declinación del VOR, rumbo del localizador, sesgo del DME, según el tipo.
    public var extra: Double
    /// "ENRT" en ruta, o el aeropuerto al que pertenece.
    public var terminalArea: String?
    public var region: String
    /// Pista, para localizadores, sendas y balizas.
    public var runway: String?
    public var name: String

    public init(
        kind: Kind, ident: String, coordinate: Coordinate, elevationFt: Int, frequencyRaw: Int,
        rangeNm: Int, extra: Double, terminalArea: String?, region: String, runway: String?, name: String
    ) {
        self.kind = kind
        self.ident = ident
        self.coordinate = coordinate
        self.elevationFt = elevationFt
        self.frequencyRaw = frequencyRaw
        self.rangeNm = rangeNm
        self.extra = extra
        self.terminalArea = terminalArea
        self.region = region
        self.runway = runway
        self.name = name
    }

    /// Frecuencia en MHz (o kHz para NDB), lista para mostrar.
    public var frequency: Double {
        kind == .ndb ? Double(frequencyRaw) : Double(frequencyRaw) / 100
    }

    /// Texto de la frecuencia: "114.50" o "320" (NDB).
    public var frequencyText: String {
        kind == .ndb ? "\(frequencyRaw)" : String(format: "%.2f", frequency)
    }

    /// Para VOR: si además tiene DME (el nombre termina en "VOR/DME" o "VORTAC").
    public var hasDME: Bool {
        let upper = name.uppercased()
        return upper.hasSuffix("VOR/DME") || upper.hasSuffix("VORTAC") || upper.hasSuffix("DME")
    }

    /// Rumbo verdadero del localizador. X-Plane guarda rumbo verdadero + 360 × magnético en algunos ciclos.
    public var localizerCourseTrue: Double? {
        guard kind == .localizer || kind == .localizerOnly else { return nil }
        return extra.truncatingRemainder(dividingBy: 360)
    }
}

public enum NavaidParser {
    public static func parse(contentsOf url: URL) throws -> ParseResult<Navaid> {
        parse(try TextLines.read(url))
    }

    public static func parse(_ data: Data) -> ParseResult<Navaid> {
        parseDatFile(data, parseLine: parseLine)
    }

    static func parseLine(_ line: Substring) -> Navaid? {
        guard let space = line.firstIndex(where: { $0 == " " || $0 == "\t" }),
              let code = Int(line[..<space]),
              let kind = Navaid.Kind(rawValue: code)
        else { return nil }

        // Los que tienen pista (localizador, senda, balizas) tienen un campo más antes del nombre.
        let hasRunway: Bool
        switch kind {
        case .localizer, .localizerOnly, .glideslope, .outerMarker, .middleMarker, .innerMarker:
            hasRunway = true
        default:
            hasRunway = false
        }
        let fixed = hasRunway ? 11 : 10
        let f = whitespaceFields(line, maxFields: fixed + 1)
        guard f.count >= fixed,
              let lat = Double(f[1]), let lon = Double(f[2]),
              let elev = Int(f[3]), let freq = Int(f[4]), let range = Int(f[5]),
              let extra = Double(f[6])
        else { return nil }
        let coordinate = Coordinate(latitude: lat, longitude: lon)
        guard coordinate.isValid else { return nil }
        let area = String(f[8])
        return Navaid(
            kind: kind,
            ident: String(f[7]),
            coordinate: coordinate,
            elevationFt: elev,
            frequencyRaw: freq,
            rangeNm: range,
            extra: extra,
            terminalArea: area == "ENRT" ? nil : area,
            region: String(f[9]),
            runway: hasRunway ? String(f[10]) : nil,
            name: f.count > fixed ? String(f[fixed]) : ""
        )
    }
}
