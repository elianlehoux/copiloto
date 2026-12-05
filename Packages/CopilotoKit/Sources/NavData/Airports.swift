import Foundation

/// Un aeropuerto de `apt.dat`, con lo que la app necesita: pistas, puestos,
/// frecuencias y datos generales. Las calles de rodaje y la señalización se ignoran.
public struct Airport: Hashable, Sendable, Codable {
    public enum Kind: Int, Sendable, Codable {
        case land = 1
        case seaplaneBase = 16
        case heliport = 17
    }

    /// Código de X-Plane: casi siempre el OACI ("SABE"), a veces uno local ("XSA000I").
    public var ident: String
    public var name: String
    public var kind: Kind
    public var elevationFt: Int
    public var icao: String?
    public var iata: String?
    public var faa: String?
    public var city: String?
    public var state: String?
    public var country: String?
    public var region: String?
    /// Punto de referencia oficial, si el archivo lo trae.
    public var datum: Coordinate?
    public var transitionAltitudeFt: Int?
    public var transitionLevelFt: Int?
    public var runways: [Runway]
    public var helipadCount: Int
    public var ramps: [Ramp]
    public var frequencies: [Frequency]

    public init(
        ident: String, name: String, kind: Kind, elevationFt: Int,
        icao: String? = nil, iata: String? = nil, faa: String? = nil,
        city: String? = nil, state: String? = nil, country: String? = nil, region: String? = nil,
        datum: Coordinate? = nil, transitionAltitudeFt: Int? = nil, transitionLevelFt: Int? = nil,
        runways: [Runway] = [], helipadCount: Int = 0, ramps: [Ramp] = [], frequencies: [Frequency] = []
    ) {
        self.ident = ident
        self.name = name
        self.kind = kind
        self.elevationFt = elevationFt
        self.icao = icao
        self.iata = iata
        self.faa = faa
        self.city = city
        self.state = state
        self.country = country
        self.region = region
        self.datum = datum
        self.transitionAltitudeFt = transitionAltitudeFt
        self.transitionLevelFt = transitionLevelFt
        self.runways = runways
        self.helipadCount = helipadCount
        self.ramps = ramps
        self.frequencies = frequencies
    }

    /// Dónde dibujarlo: el punto de referencia, o el centro de las pistas, o el primer puesto.
    public var coordinate: Coordinate? {
        if let datum { return datum }
        let ends = runways.flatMap(\.ends).map(\.coordinate)
        if !ends.isEmpty {
            let lat = ends.map(\.latitude).reduce(0, +) / Double(ends.count)
            let lon = ends.map(\.longitude).reduce(0, +) / Double(ends.count)
            return Coordinate(latitude: lat, longitude: lon)
        }
        return ramps.first?.coordinate
    }

    /// La pista más larga, en metros.
    public var longestRunwayM: Double {
        runways.map(\.lengthM).max() ?? 0
    }

    /// Si tiene alguna pista pavimentada (asfalto o concreto).
    public var hasPavedRunway: Bool {
        runways.contains { $0.isPaved }
    }
}

public struct Runway: Hashable, Sendable, Codable {
    public var widthM: Double
    /// Código de superficie de X-Plane: 1 asfalto, 2 concreto, 3 pasto, 4 tierra, 5 grava, 13 agua, 14 nieve, 15 transparente, 20–38 asfalto/concreto de distintos tonos.
    public var surface: Int
    public var ends: [RunwayEnd]

    public init(widthM: Double, surface: Int, ends: [RunwayEnd]) {
        self.widthM = widthM
        self.surface = surface
        self.ends = ends
    }

    public var isPaved: Bool {
        surface == 1 || surface == 2 || (20...38).contains(surface) || (50...57).contains(surface)
    }

    public var isWater: Bool { surface == 13 }

    /// Largo entre cabeceras, en metros.
    public var lengthM: Double {
        guard ends.count == 2 else { return 0 }
        return Geo.distanceMeters(ends[0].coordinate, ends[1].coordinate)
    }

    /// "13/31"
    public var name: String {
        ends.map(\.ident).joined(separator: "/")
    }
}

public struct RunwayEnd: Hashable, Sendable, Codable {
    public var ident: String
    public var coordinate: Coordinate
    public var displacedThresholdM: Double
    public var overrunM: Double

    public init(ident: String, coordinate: Coordinate, displacedThresholdM: Double = 0, overrunM: Double = 0) {
        self.ident = ident
        self.coordinate = coordinate
        self.displacedThresholdM = displacedThresholdM
        self.overrunM = overrunM
    }
}

/// Un puesto de estacionamiento o de inicio (fila 1300). Es lo que pide la Web API para empezar en rampa.
public struct Ramp: Hashable, Sendable, Codable {
    public var name: String
    public var coordinate: Coordinate
    public var headingTrue: Double
    /// "gate", "hangar", "tie_down" o "misc".
    public var type: String
    /// "heavy", "jets", "turboprops", "props", "helos", "fighters", "all".
    public var aircraftTypes: [String]

    public init(name: String, coordinate: Coordinate, headingTrue: Double, type: String, aircraftTypes: [String]) {
        self.name = name
        self.coordinate = coordinate
        self.headingTrue = headingTrue
        self.type = type
        self.aircraftTypes = aircraftTypes
    }

    /// Si sirve para un avión a reacción de línea (como el 737).
    public var acceptsJets: Bool {
        aircraftTypes.contains { $0 == "jets" || $0 == "heavy" || $0 == "all" }
    }
}

public struct Frequency: Hashable, Sendable, Codable {
    public enum Kind: Int, Sendable, Codable {
        case atis = 0, unicom, clearance, ground, tower, approach, departure

        public var spanishName: String {
            switch self {
            case .atis: return "ATIS"
            case .unicom: return "Unicom"
            case .clearance: return "Autorizaciones"
            case .ground: return "Superficie"
            case .tower: return "Torre"
            case .approach: return "Aproximación"
            case .departure: return "Salidas"
            }
        }
    }

    public var kind: Kind
    /// Frecuencia en kHz (118575 = 118,575 MHz).
    public var kHz: Int
    public var name: String

    public init(kind: Kind, kHz: Int, name: String) {
        self.kind = kind
        self.kHz = kHz
        self.name = name
    }

    public var mhzText: String {
        String(format: "%.3f", Double(kHz) / 1000)
    }
}

public enum Geo {
    /// Distancia de círculo máximo en metros.
    public static func distanceMeters(_ a: Coordinate, _ b: Coordinate) -> Double {
        let r = 6_371_008.8
        let p1 = a.latitude * .pi / 180, p2 = b.latitude * .pi / 180
        let dp = p2 - p1, dl = (b.longitude - a.longitude) * .pi / 180
        let h = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * r * asin(min(1, sqrt(h)))
    }

    public static func distanceNm(_ a: Coordinate, _ b: Coordinate) -> Double {
        distanceMeters(a, b) / 1852
    }
}

/// Lee `apt.dat` rápido: recorre los bytes y solo convierte a texto las filas que importan.
/// Un `apt.dat` global pesa unos 380 MB y tiene millones de filas de rodajes y señales.
public enum AirportParser {
    public struct Result: Sendable {
        public var header: FileHeader?
        public var airports: [Airport]
        public var skippedCount: Int
        public var skippedLines: [Int]
    }

    public static func parse(contentsOf url: URL) throws -> Result {
        parse(try TextLines.read(url))
    }

    public static func parse(_ data: Data) -> Result {
        var builder = Builder()
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            let bytes = raw.bindMemory(to: UInt8.self)
            let count = bytes.count
            var lineStart = 0
            var lineNumber = 0
            while lineStart < count {
                var lineEnd = lineStart
                while lineEnd < count, bytes[lineEnd] != 0x0A { lineEnd += 1 }
                lineNumber += 1
                var end = lineEnd
                if end > lineStart, bytes[end - 1] == 0x0D { end -= 1 }
                if !builder.consume(bytes: bytes, start: lineStart, end: end, lineNumber: lineNumber) {
                    break
                }
                lineStart = lineEnd + 1
            }
        }
        builder.finishAirport()
        return Result(
            header: builder.header,
            airports: builder.airports,
            skippedCount: builder.skippedCount,
            skippedLines: builder.skippedLines
        )
    }

    struct Builder {
        var header: FileHeader?
        var airports: [Airport] = []
        var current: Airport?
        var skippedCount = 0
        var skippedLines: [Int] = []

        mutating func skip(_ line: Int) {
            skippedCount += 1
            if skippedLines.count < 50 { skippedLines.append(line) }
        }

        // El punto de referencia viene en dos filas separadas; se arma al cerrar el aeropuerto.
        var datumLatitude: Double?
        var datumLongitude: Double?

        mutating func finishAirport() {
            if var airport = current {
                if let lat = datumLatitude, let lon = datumLongitude {
                    let c = Coordinate(latitude: lat, longitude: lon)
                    if c.isValid { airport.datum = c }
                }
                airports.append(airport)
            }
            current = nil
            datumLatitude = nil
            datumLongitude = nil
        }

        /// Devuelve `false` al llegar al "99" final.
        mutating func consume(bytes: UnsafeBufferPointer<UInt8>, start: Int, end: Int, lineNumber: Int) -> Bool {
            if lineNumber == 1 { return true }
            var i = start
            while i < end, bytes[i] == 0x20 || bytes[i] == 0x09 { i += 1 }
            if i == end { return true }
            // Código de fila: número al principio de la línea.
            var code = 0
            var digits = 0
            while i < end, bytes[i] >= 0x30, bytes[i] <= 0x39, digits < 5 {
                code = code * 10 + Int(bytes[i] - 0x30)
                i += 1
                digits += 1
            }
            if digits == 0 { return true }
            if lineNumber == 2 {
                header = FileHeader.parse(versionLine: text(bytes, start, end))
                return true
            }
            switch code {
            case 1, 16, 17, 100, 101, 102, 1300, 1302, 50...56, 1050...1056:
                break
            case 99:
                return false
            default:
                return true
            }
            let line = Substring(text(bytes, start, end))
            if !handle(code: code, line: line) { skip(lineNumber) }
            return true
        }

        private func text(_ bytes: UnsafeBufferPointer<UInt8>, _ start: Int, _ end: Int) -> String {
            String(decoding: UnsafeBufferPointer(rebasing: bytes[start..<end]), as: UTF8.self)
        }

        mutating func handle(code: Int, line: Substring) -> Bool {
            switch code {
            case 1, 16, 17:
                finishAirport()
                // 1  18 0 0 SABE Jorge Newbery Aeroparque
                let f = whitespaceFields(line, maxFields: 6)
                guard f.count >= 5, let elevation = Int(f[1]), let kind = Airport.Kind(rawValue: code) else {
                    return false
                }
                current = Airport(
                    ident: String(f[4]),
                    name: f.count > 5 ? String(f[5]) : "",
                    kind: kind,
                    elevationFt: elevation
                )
                return true
            case 100:
                return addLandRunway(line)
            case 101:
                return addWaterRunway(line)
            case 102:
                guard current != nil else { return false }
                current?.helipadCount += 1
                return true
            case 1300:
                return addRamp(line)
            case 1302:
                return addMetadata(line)
            default:
                return addFrequency(code: code, line: line)
            }
        }

        // 100 45.00 2 735 0.25 1 3 0  13 -34.55 -58.42 0 337 3 1 0 1  31 -34.56 -58.40 377 0 3 1 0 1
        mutating func addLandRunway(_ line: Substring) -> Bool {
            guard current != nil else { return false }
            let f = whitespaceFields(line)
            guard f.count >= 26, let width = Double(f[1]), let surface = Int(f[2]) else { return false }
            var ends: [RunwayEnd] = []
            for base in [8, 17] {
                guard let lat = Double(f[base + 1]), let lon = Double(f[base + 2]),
                      let displaced = Double(f[base + 3]), let overrun = Double(f[base + 4])
                else { return false }
                let c = Coordinate(latitude: lat, longitude: lon)
                guard c.isValid else { return false }
                ends.append(RunwayEnd(ident: String(f[base]), coordinate: c, displacedThresholdM: displaced, overrunM: overrun))
            }
            current?.runways.append(Runway(widthM: width, surface: surface, ends: ends))
            return true
        }

        // 101 49 1 08 35.04420900 -106.59855700 26 35.04420911 -106.57113900
        mutating func addWaterRunway(_ line: Substring) -> Bool {
            guard current != nil else { return false }
            let f = whitespaceFields(line)
            guard f.count >= 9, let width = Double(f[1]) else { return false }
            var ends: [RunwayEnd] = []
            for base in [3, 6] {
                guard let lat = Double(f[base + 1]), let lon = Double(f[base + 2]) else { return false }
                ends.append(RunwayEnd(ident: String(f[base]), coordinate: Coordinate(latitude: lat, longitude: lon)))
            }
            current?.runways.append(Runway(widthM: width, surface: 13, ends: ends))
            return true
        }

        // 1300 -34.565477 -58.407667 213.6 tie_down jets|turboprops|props 57
        mutating func addRamp(_ line: Substring) -> Bool {
            guard current != nil else { return false }
            let f = whitespaceFields(line, maxFields: 7)
            guard f.count >= 6, let lat = Double(f[1]), let lon = Double(f[2]), let heading = Double(f[3]) else {
                return false
            }
            let c = Coordinate(latitude: lat, longitude: lon)
            guard c.isValid else { return false }
            current?.ramps.append(Ramp(
                name: f.count > 6 ? String(f[6]) : "",
                coordinate: c,
                headingTrue: heading,
                type: String(f[4]),
                aircraftTypes: f[5].split(separator: "|").map(String.init)
            ))
            return true
        }

        // 1302 transition_alt 3000
        mutating func addMetadata(_ line: Substring) -> Bool {
            guard current != nil else { return false }
            let f = whitespaceFields(line, maxFields: 3)
            guard f.count >= 2 else { return false }
            let value = f.count > 2 ? String(f[2]) : ""
            switch f[1] {
            case "icao_code": current?.icao = value.isEmpty ? nil : value
            case "iata_code": current?.iata = value.isEmpty ? nil : value
            case "faa_code": current?.faa = value.isEmpty ? nil : value
            case "city": current?.city = value.isEmpty ? nil : value
            case "state": current?.state = value.isEmpty ? nil : value
            case "country": current?.country = value.isEmpty ? nil : value
            case "region_code": current?.region = value.isEmpty ? nil : value
            case "transition_alt": current?.transitionAltitudeFt = Int(value)
            case "transition_level": current?.transitionLevelFt = Int(value)
            case "datum_lat": datumLatitude = Double(value)
            case "datum_lon": datumLongitude = Double(value)
            default: break
            }
            return true
        }

        // 1054 118850 TWR   (kHz)   ·   54 11885 TWR   (decenas de kHz, formato viejo)
        mutating func addFrequency(code: Int, line: Substring) -> Bool {
            guard current != nil else { return false }
            let f = whitespaceFields(line, maxFields: 3)
            guard f.count >= 2, let raw = Int(f[1]) else { return false }
            let isNew = code >= 1050
            guard let kind = Frequency.Kind(rawValue: (isNew ? code - 1050 : code - 50)) else { return false }
            let kHz = isNew ? raw : raw * 10
            current?.frequencies.append(Frequency(kind: kind, kHz: kHz, name: f.count > 2 ? String(f[2]) : ""))
            return true
        }
    }
}
