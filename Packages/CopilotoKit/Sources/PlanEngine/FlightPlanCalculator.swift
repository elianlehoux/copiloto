import Foundation
import NavData
import RouteEngine

/// Aeropuerto alternativo elegido para el destino.
public struct AlternateAirport: Hashable, Sendable {
    public var ident: String
    public var name: String
    public var coordinate: Coordinate
    public var elevationFt: Int
    /// Distancia directa desde el destino.
    public var distanceNm: Double
    public var longestRunwayM: Double

    public init(ident: String, name: String, coordinate: Coordinate, elevationFt: Int, distanceNm: Double, longestRunwayM: Double) {
        self.ident = ident
        self.name = name
        self.coordinate = coordinate
        self.elevationFt = elevationFt
        self.distanceNm = distanceNm
        self.longestRunwayM = longestRunwayM
    }
}

public enum FlightRules: String, Sendable {
    case ifr, vfr
}

public struct FlightPlanInput: Sendable {
    public var aircraft: AircraftProfile
    /// Puntos de aeropuerto a aeropuerto, en orden.
    public var path: [RouteWaypoint]
    public var originElevationFt: Int
    public var destinationElevationFt: Int
    /// Altitud de crucero en pies; `nil` para que la elija el motor.
    public var cruiseFt: Int?
    public var payloadKg: Double?
    public var alternate: AlternateAirport?
    public var extraFuelKg: Double
    public var rules: FlightRules
    /// Viento promedio a lo largo de la ruta en crucero: positivo de cola, negativo de frente.
    public var windComponentKt: Double

    public init(aircraft: AircraftProfile, path: [RouteWaypoint], originElevationFt: Int, destinationElevationFt: Int,
                cruiseFt: Int? = nil, payloadKg: Double? = nil, alternate: AlternateAirport? = nil,
                extraFuelKg: Double = 0, rules: FlightRules = .ifr, windComponentKt: Double = 0) {
        self.aircraft = aircraft
        self.path = path
        self.originElevationFt = originElevationFt
        self.destinationElevationFt = destinationElevationFt
        self.cruiseFt = cruiseFt
        self.payloadKg = payloadKg
        self.alternate = alternate
        self.extraFuelKg = extraFuelKg
        self.rules = rules
        self.windComponentKt = windComponentKt
    }

    public init(aircraft: AircraftProfile, route: RouteOption, originElevationFt: Int, destinationElevationFt: Int,
                cruiseFt: Int? = nil, payloadKg: Double? = nil, alternate: AlternateAirport? = nil, extraFuelKg: Double = 0,
                windComponentKt: Double = 0) {
        self.init(aircraft: aircraft, path: route.waypoints, originElevationFt: originElevationFt,
                  destinationElevationFt: destinationElevationFt, cruiseFt: cruiseFt, payloadKg: payloadKg,
                  alternate: alternate, extraFuelKg: extraFuelKg, windComponentKt: windComponentKt)
    }
}

/// Ascenso, crucero y descenso de un vuelo, sin viento (atmósfera estándar).
public struct VerticalGeometry: Hashable, Sendable {
    public var cruiseFt: Int
    public var climbNm: Double
    public var cruiseNm: Double
    public var descentNm: Double
    public var climbMinutes: Double
    public var cruiseMinutes: Double
    public var descentMinutes: Double
    /// `false` si el tramo es tan corto que no llega al nivel pedido.
    public var reachesCruise: Bool

    public var distanceNm: Double { climbNm + cruiseNm + descentNm }
}

public struct ProfilePoint: Hashable, Sendable {
    public enum Kind: String, Sendable {
        case origin, waypoint, topOfClimb, topOfDescent, destination
    }
    public var distanceNm: Double
    public var altitudeFt: Int
    public var label: String
    public var kind: Kind
}

public struct FuelPlan: Hashable, Sendable {
    public var taxiKg: Double
    public var tripKg: Double
    public var contingencyKg: Double
    public var alternateKg: Double
    public var finalReserveKg: Double
    public var extraKg: Double

    /// Lo que hay que cargar antes de encender motores.
    public var blockKg: Double { taxiKg + tripKg + contingencyKg + alternateKg + finalReserveKg + extraKg }
    /// Lo que queda en los tanques al aterrizar si todo sale como se planeó.
    public var landingKg: Double { blockKg - taxiKg - tripKg }
}

public struct WeightPlan: Hashable, Sendable {
    public var payloadKg: Double
    public var zeroFuelKg: Double
    public var takeoffKg: Double
    public var landingKg: Double
}

public struct FlightPlanResult: Sendable {
    public var aircraft: AircraftProfile
    public var distanceNm: Double
    public var trueCourse: Double
    public var suggestedCruiseFt: Int
    public var geometry: VerticalGeometry
    public var flightMinutes: Double
    public var fuel: FuelPlan
    public var weights: WeightPlan
    public var alternate: AlternateAirport?
    public var profile: [ProfilePoint]
    /// Viento promedio usado en crucero (positivo de cola).
    public var windComponentKt: Double
    /// Avisos en castellano para mostrar tal cual (pesos pasados, combustible que no entra, etc.).
    public var warnings: [String]

    public var cruiseFL: Int { geometry.cruiseFt / 100 }
}

/// Calcula nivel, perfil vertical, tiempos, combustible y pesos de un vuelo.
public enum FlightPlanCalculator {
    /// Para elegir el nivel: el ascenso y el descenso no deben ocupar más que esta parte del vuelo.
    static let climbDescentShare = 0.7

    public static func calculate(_ input: FlightPlanInput) -> FlightPlanResult {
        let ac = input.aircraft
        let distance = pathDistance(input.path)
        let course = input.path.count >= 2 ? Geo.initialCourse(input.path.first!.coordinate, input.path.last!.coordinate) : 0
        let e1 = input.originElevationFt, e2 = input.destinationElevationFt
        let suggested = suggestCruise(distanceNm: distance, trueCourse: course, aircraft: ac,
                                      originElevationFt: e1, destinationElevationFt: e2, rules: input.rules)
        var warnings: [String] = []
        var requested = input.cruiseFt ?? suggested
        if requested > ac.ceilingFt {
            warnings.append("\(ac.name) no sube más de FL\(ac.ceilingFt / 100): uso ese techo.")
            requested = ac.ceilingFt
        }
        let wind = input.windComponentKt
        let geo = geometry(distanceNm: distance, cruiseFt: requested, aircraft: ac, originElevationFt: e1, destinationElevationFt: e2, windKt: wind)
        if !geo.reachesCruise {
            warnings.append("El vuelo es corto para FL\(requested / 100): llega como mucho a \(geo.cruiseFt) pies.")
        }
        if input.cruiseFt != nil, !isValidLevel(requested, trueCourse: course, rules: input.rules), geo.reachesCruise {
            let sentido = (0..<180).contains(Int(course.rounded()) % 360) ? "este" : "oeste"
            warnings.append("FL\(requested / 100) no respeta la regla semicircular para un rumbo hacia el \(sentido) (sugerido FL\(suggested / 100)).")
        }

        let payload = input.payloadKg ?? ac.typicalPayloadKg
        let zfw = ac.operatingEmptyKg + payload

        // Combustible y pesos dependen uno del otro: tres vueltas alcanzan.
        var takeoff = zfw + ac.maxFuelKg * 0.3
        var fuel = FuelPlan(taxiKg: ac.taxiFuelKg, tripKg: 0, contingencyKg: 0, alternateKg: 0, finalReserveKg: 0, extraKg: input.extraFuelKg)
        for _ in 0..<3 {
            let trip = tripFuel(geo, aircraft: ac, averageWeightKg: takeoff - fuel.tripKg / 2)
            let landing = takeoff - trip
            fuel.tripKg = trip
            fuel.contingencyKg = max(0.05 * trip, ac.holdingFuelKgH * 5 / 60 * weightFactor(landing, ac))
            fuel.finalReserveKg = ac.holdingFuelKgH * ac.finalReserveMinutes / 60 * weightFactor(landing, ac)
            if let alt = input.alternate {
                let d = alt.distanceNm * 1.1
                let fl = suggestCruise(distanceNm: d, trueCourse: 0, aircraft: ac, originElevationFt: e2,
                                       destinationElevationFt: alt.elevationFt, rules: input.rules, maxFt: 25_000)
                let g = geometry(distanceNm: d, cruiseFt: fl, aircraft: ac, originElevationFt: e2, destinationElevationFt: alt.elevationFt)
                fuel.alternateKg = tripFuel(g, aircraft: ac, averageWeightKg: landing)
            }
            takeoff = zfw + fuel.blockKg - fuel.taxiKg
        }
        fuel = rounded(fuel, step: ac.category == .jet ? 10 : 1)
        let weights = WeightPlan(payloadKg: payload, zeroFuelKg: zfw, takeoffKg: zfw + fuel.blockKg - fuel.taxiKg,
                                 landingKg: zfw + fuel.landingKg)

        if input.alternate == nil {
            warnings.append("Sin aeropuerto alternativo: no se suma combustible para ir a otro lado.")
        }
        if fuel.blockKg > ac.maxFuelKg {
            warnings.append("El combustible (\(kg(fuel.blockKg))) no entra en los tanques (\(kg(ac.maxFuelKg))). Hay que hacer una escala o llevar menos carga.")
        }
        if zfw > ac.maxZeroFuelKg {
            warnings.append("Peso sin combustible \(kg(zfw)): pasa el máximo de \(kg(ac.maxZeroFuelKg)). Bajá la carga.")
        }
        if weights.takeoffKg > ac.maxTakeoffKg {
            warnings.append("Peso de despegue \(kg(weights.takeoffKg)): pasa el máximo de \(kg(ac.maxTakeoffKg)).")
        }
        if weights.landingKg > ac.maxLandingKg {
            warnings.append("Peso de aterrizaje \(kg(weights.landingKg)): pasa el máximo de \(kg(ac.maxLandingKg)).")
        }

        return FlightPlanResult(
            aircraft: ac, distanceNm: distance, trueCourse: course, suggestedCruiseFt: suggested,
            geometry: geo,
            flightMinutes: geo.climbMinutes + geo.cruiseMinutes + geo.descentMinutes + ac.approachMinutes,
            fuel: fuel, weights: weights, alternate: input.alternate,
            profile: profile(path: input.path, geometry: geo, originElevationFt: e1, destinationElevationFt: e2),
            windComponentKt: wind,
            warnings: warnings
        )
    }

    // MARK: Nivel de crucero

    /// Niveles permitidos por la regla semicircular (OACI): hacia el este (rumbo 000–179) impares,
    /// hacia el oeste pares. Arriba de FL290, cada 2000 pies (RVSM). En VFR se suman 500 pies.
    public static func validLevels(trueCourse: Double, rules: FlightRules, upToFt: Int) -> [Int] {
        let east = (0..<180).contains((Int(trueCourse.rounded()) % 360 + 360) % 360)
        var levels: [Int] = []
        switch rules {
        case .ifr:
            var ft = east ? 3_000 : 2_000
            while ft < 29_000 { levels.append(ft); ft += 2_000 }
            ft = east ? 29_000 : 30_000
            while ft <= 41_000 { levels.append(ft); ft += 2_000 }
        case .vfr:
            var ft = east ? 3_500 : 4_500
            while ft <= 19_500 { levels.append(ft); ft += 2_000 }
        }
        return levels.filter { $0 <= upToFt }
    }

    public static func isValidLevel(_ ft: Int, trueCourse: Double, rules: FlightRules) -> Bool {
        validLevels(trueCourse: trueCourse, rules: rules, upToFt: 60_000).contains(ft)
    }

    /// El nivel más alto que conviene: respeta la regla semicircular, el techo del avión y deja
    /// al menos un 30 % del vuelo en crucero (un vuelo corto no sube a FL370).
    public static func suggestCruise(distanceNm: Double, trueCourse: Double, aircraft ac: AircraftProfile,
                                     originElevationFt e1: Int, destinationElevationFt e2: Int,
                                     rules: FlightRules = .ifr, maxFt: Int? = nil) -> Int {
        let top = min(ac.ceilingFt, ac.maxPreferredFL * 100, maxFt ?? .max)
        let floor = max(e1, e2) + 1_500
        let levels = validLevels(trueCourse: trueCourse, rules: rules, upToFt: top).filter { $0 >= floor }
        for level in levels.reversed() {
            let climb = climbNm(from: e1, to: level, ac)
            let descent = descentNm(from: level, to: e2, ac)
            if climb + descent <= distanceNm * climbDescentShare { return level }
        }
        return levels.first ?? ((floor + 999) / 1_000 * 1_000)
    }

    // MARK: Perfil

    static func climbNm(from e: Int, to alt: Int, _ ac: AircraftProfile, windKt: Double = 0) -> Double {
        Double(max(0, alt - e)) / ac.climbRateFpm * max(40, ac.climbTASKt + windKt / 2) / 60
    }

    static func descentNm(from alt: Int, to e: Int, _ ac: AircraftProfile) -> Double {
        Double(max(0, alt - e)) / 1_000 * ac.descentNmPer1000Ft
    }

    /// - Parameter windKt: viento de cola (positivo) o de frente (negativo) en crucero; en ascenso y descenso se toma la mitad.
    public static func geometry(distanceNm d: Double, cruiseFt: Int, aircraft ac: AircraftProfile,
                                originElevationFt e1: Int, destinationElevationFt e2: Int, windKt: Double = 0) -> VerticalGeometry {
        var alt = cruiseFt
        var climb = climbNm(from: e1, to: alt, ac, windKt: windKt)
        var descent = descentNm(from: alt, to: e2, ac)
        var reaches = true
        if climb + descent > d {
            // Se cruzan antes: el techo del vuelo es donde se juntan el ascenso y el descenso.
            let a = max(40, ac.climbTASKt + windKt / 2) / 60 / ac.climbRateFpm
            let b = ac.descentNmPer1000Ft / 1_000
            let peak = (d + Double(e1) * a + Double(e2) * b) / (a + b)
            alt = max(max(e1, e2), Int(peak))
            climb = climbNm(from: e1, to: alt, ac, windKt: windKt)
            descent = max(0, d - climb)
            reaches = false
        }
        let cruise = max(0, d - climb - descent)
        return VerticalGeometry(
            cruiseFt: alt, climbNm: climb, cruiseNm: cruise, descentNm: descent,
            climbMinutes: Double(max(0, alt - e1)) / ac.climbRateFpm,
            cruiseMinutes: cruise / max(40, ac.cruiseTASKt + windKt) * 60,
            descentMinutes: descent / max(40, ac.descentTASKt + windKt / 2) * 60,
            reachesCruise: reaches
        )
    }

    static func profile(path: [RouteWaypoint], geometry g: VerticalGeometry, originElevationFt e1: Int, destinationElevationFt e2: Int) -> [ProfilePoint] {
        guard let first = path.first else { return [] }
        let total = g.distanceNm
        func altitude(at d: Double) -> Int {
            if d <= g.climbNm, g.climbNm > 0 { return e1 + Int(Double(g.cruiseFt - e1) * d / g.climbNm) }
            if d >= total - g.descentNm, g.descentNm > 0 { return e2 + Int(Double(g.cruiseFt - e2) * (total - d) / g.descentNm) }
            return g.cruiseFt
        }
        var points = [ProfilePoint(distanceNm: 0, altitudeFt: e1, label: first.ident, kind: .origin)]
        var dist = 0.0
        var previous = first
        for (i, wp) in path.enumerated().dropFirst() {
            dist += Geo.distanceNm(previous.coordinate, wp.coordinate)
            previous = wp
            let last = i == path.count - 1
            points.append(ProfilePoint(distanceNm: last ? total : dist, altitudeFt: last ? e2 : altitude(at: dist),
                                       label: wp.ident, kind: last ? .destination : .waypoint))
        }
        points.append(ProfilePoint(distanceNm: g.climbNm, altitudeFt: g.cruiseFt, label: "TOC", kind: .topOfClimb))
        points.append(ProfilePoint(distanceNm: total - g.descentNm, altitudeFt: g.cruiseFt, label: "TOD", kind: .topOfDescent))
        return points.sorted { $0.distanceNm < $1.distanceNm }
    }

    // MARK: Combustible

    /// Con más peso el avión gasta más, pero no en proporción directa.
    static func weightFactor(_ weightKg: Double, _ ac: AircraftProfile) -> Double {
        0.5 + 0.5 * weightKg / ac.referenceWeightKg
    }

    static func tripFuel(_ g: VerticalGeometry, aircraft ac: AircraftProfile, averageWeightKg: Double) -> Double {
        let raw = g.climbMinutes / 60 * ac.climbFuelKgH
            + g.cruiseMinutes / 60 * ac.cruiseFuelKgH
            + g.descentMinutes / 60 * ac.descentFuelKgH
            + ac.approachMinutes / 60 * ac.holdingFuelKgH
        return raw * weightFactor(averageWeightKg, ac)
    }

    static func rounded(_ f: FuelPlan, step: Double) -> FuelPlan {
        func r(_ v: Double) -> Double { (v / step).rounded(.up) * step }
        return FuelPlan(taxiKg: r(f.taxiKg), tripKg: r(f.tripKg), contingencyKg: r(f.contingencyKg),
                        alternateKg: r(f.alternateKg), finalReserveKg: r(f.finalReserveKg), extraKg: f.extraKg)
    }

    static func pathDistance(_ path: [RouteWaypoint]) -> Double {
        zip(path, path.dropFirst()).reduce(0) { $0 + Geo.distanceNm($1.0.coordinate, $1.1.coordinate) }
    }

    /// "62.732 kg", con punto de miles como se escribe en Argentina.
    public static func kg(_ v: Double) -> String {
        "\(thousands(Int(v.rounded()))) kg"
    }

    public static func thousands(_ n: Int) -> String {
        let digits = String(abs(n))
        var out = ""
        for (i, c) in digits.enumerated() {
            if i > 0, (digits.count - i) % 3 == 0 { out.append(".") }
            out.append(c)
        }
        return n < 0 ? "-" + out : out
    }
}

extension Geo {
    /// Rumbo verdadero inicial del círculo máximo de `a` a `b`, en grados (0–360).
    public static func initialCourse(_ a: Coordinate, _ b: Coordinate) -> Double {
        let φ1 = a.latitude * .pi / 180, φ2 = b.latitude * .pi / 180
        let Δλ = (b.longitude - a.longitude) * .pi / 180
        let y = sin(Δλ) * cos(φ2)
        let x = cos(φ1) * sin(φ2) - sin(φ1) * cos(φ2) * cos(Δλ)
        let θ = atan2(y, x) * 180 / .pi
        return (θ + 360).truncatingRemainder(dividingBy: 360)
    }
}
