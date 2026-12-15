import Foundation
import NavData

/// Plan de vuelo en el formato .fms v11 de X-Plane (lo leen el FMC del 737, el G1000 y los GPS).
/// Va en `X-Plane 12/Output/FMS plans/`. Formato: developer.x-plane.com/article/flightplan-files-v11-fms-file-format
public struct FMSFile: Hashable, Sendable {
    public struct Waypoint: Hashable, Sendable {
        /// 1 aeropuerto, 2 NDB, 3 VOR, 11 punto, 28 lat/lon sin nombre.
        public var type: Int
        public var ident: String
        /// "ADEP", "ADES", "DRCT" o el nombre de la aerovía.
        public var via: String
        public var altitudeFt: Double
        public var coordinate: Coordinate

        public init(type: Int, ident: String, via: String, altitudeFt: Double, coordinate: Coordinate) {
            self.type = type
            self.ident = ident
            self.via = via
            self.altitudeFt = altitudeFt
            self.coordinate = coordinate
        }
    }

    public var cycle: String
    public var departure: String
    public var departureRunway: String?
    public var sid: String?
    public var sidTransition: String?
    public var destination: String
    public var destinationRunway: String?
    public var star: String?
    public var starTransition: String?
    public var approach: String?
    /// Transición de la aproximación ("IRETI"): empalma la llegada con la aproximación.
    public var approachTransition: String?
    public var waypoints: [Waypoint]

    public init(cycle: String, departure: String, departureRunway: String? = nil, sid: String? = nil, sidTransition: String? = nil,
                destination: String, destinationRunway: String? = nil, star: String? = nil, starTransition: String? = nil,
                approach: String? = nil, approachTransition: String? = nil, waypoints: [Waypoint]) {
        self.cycle = cycle
        self.departure = departure
        self.departureRunway = departureRunway
        self.sid = sid
        self.sidTransition = sidTransition
        self.destination = destination
        self.destinationRunway = destinationRunway
        self.star = star
        self.starTransition = starTransition
        self.approach = approach
        self.approachTransition = approachTransition
        self.waypoints = waypoints
    }

    /// Nombre de archivo que usa X-Plane: "SABESACO" (se escribe así en el CO ROUTE del FMC).
    public var name: String { departure + destination }

    /// Arma el archivo desde una ruta del motor.
    /// - Parameters:
    ///   - kind: tipo de cada punto (2 NDB, 3 VOR, 11 punto); lo sabe el índice de navegación.
    ///   - departureRunway/arrivalRunway: "13", "01"… Si hay SID o STAR conviene darlas.
    public static func make(route r: RouteOption, cycle: String, departureRunway: String?, arrivalRunway: String?,
                            approach: String?, approachTransition: String? = nil, originElevationFt: Int, destinationElevationFt: Int,
                            kind userKind: (RouteWaypoint) -> Int) -> FMSFile {
        // Los puntos propios (por coordenadas) van como lat/lon sin nombre en la base del avión.
        func kind(_ w: RouteWaypoint) -> Int { w.region == UserWaypoint.region ? 28 : userKind(w) }
        var points = [Waypoint(type: 1, ident: r.origin.ident, via: "ADEP", altitudeFt: Double(originElevationFt), coordinate: r.origin.coordinate)]
        points.append(Waypoint(type: kind(r.start), ident: r.start.ident, via: "DRCT", altitudeFt: 0, coordinate: r.start.coordinate))
        for s in r.steps {
            points.append(Waypoint(type: kind(s.to), ident: s.to.ident, via: s.airway ?? "DRCT", altitudeFt: 0, coordinate: s.to.coordinate))
        }
        points.append(Waypoint(type: 1, ident: r.destination.ident, via: "ADES", altitudeFt: Double(destinationElevationFt), coordinate: r.destination.coordinate))
        let depRunway = departureRunway ?? r.sid?.runways.first
        let arrRunway = arrivalRunway ?? r.star?.runways.first
        return FMSFile(
            cycle: cycle,
            departure: r.origin.ident,
            departureRunway: depRunway.map { "RW" + $0 },
            sid: r.sid?.ident,
            sidTransition: r.sid?.transition,
            destination: r.destination.ident,
            destinationRunway: arrRunway.map { "RW" + $0 },
            star: r.star?.ident,
            starTransition: r.star?.transition,
            approach: arrRunway == nil ? nil : approach,
            approachTransition: arrRunway == nil || approach == nil ? nil : approachTransition,
            waypoints: points
        )
    }

    public var text: String {
        var lines = ["I", "1100 Version", "CYCLE \(cycle)", "ADEP \(departure)"]
        if let departureRunway { lines.append("DEPRWY \(departureRunway)") }
        if departureRunway != nil, let sid {
            lines.append("SID \(sid)")
            if let sidTransition { lines.append("SIDTRANS \(sidTransition)") }
        }
        lines.append("ADES \(destination)")
        if let destinationRunway {
            lines.append("DESRWY \(destinationRunway)")
            if let star {
                lines.append("STAR \(star)")
                if let starTransition { lines.append("STARTRANS \(starTransition)") }
            }
            if let approach {
                lines.append("APP \(approach)")
                if let approachTransition { lines.append("APPTRANS \(approachTransition)") }
            }
        }
        lines.append("NUMENR \(waypoints.count)")
        for w in waypoints {
            lines.append(String(format: "%d %@ %@ %.6f %.6f %.6f", w.type, w.ident, w.via, w.altitudeFt, w.coordinate.latitude, w.coordinate.longitude))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    public enum ParseError: Error, Equatable {
        case notFMS
        case badLine(Int)
    }

    /// Lee un .fms v11 (sirve para comprobar que lo que se exporta se relee igual).
    public static func parse(_ text: String) throws -> FMSFile {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        guard lines.count >= 3, lines[1].hasPrefix("1100") else { throw ParseError.notFMS }
        var file = FMSFile(cycle: "", departure: "", destination: "", waypoints: [])
        for (i, line) in lines.enumerated().dropFirst(2) {
            let f = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard let key = f.first else { continue }
            let value = f.count > 1 ? f[1] : ""
            switch key {
            case "CYCLE": file.cycle = value
            case "ADEP", "DEP": file.departure = value
            case "DEPRWY": file.departureRunway = value
            case "SID": file.sid = value
            case "SIDTRANS": file.sidTransition = value
            case "ADES", "DES": file.destination = value
            case "DESRWY": file.destinationRunway = value
            case "STAR": file.star = value
            case "STARTRANS": file.starTransition = value
            case "APP": file.approach = value
            case "APPTRANS": file.approachTransition = value
            case "NUMENR": break
            default:
                guard f.count >= 6, let type = Int(f[0]), let alt = Double(f[3]), let lat = Double(f[4]), let lon = Double(f[5]) else {
                    throw ParseError.badLine(i + 1)
                }
                file.waypoints.append(Waypoint(type: type, ident: f[1], via: f[2], altitudeFt: alt, coordinate: Coordinate(latitude: lat, longitude: lon)))
            }
        }
        return file
    }
}
