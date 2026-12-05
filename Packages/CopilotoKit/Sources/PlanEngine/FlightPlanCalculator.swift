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

/// Altura mínima segura (MORA) a una distancia de la salida.
public struct TerrainSample: Hashable, Sendable {
    public var distanceNm: Double
    public var minimumSafeFt: Int

    public init(distanceNm: Double, minimumSafeFt: Int) {
        self.distanceNm = distanceNm
        self.minimumSafeFt = minimumSafeFt
    }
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
    /// Altura mínima segura a lo largo del recorrido (de `earth_mora.dat`), si se conoce.
    public var minimumSafe: [TerrainSample]

    public init(aircraft: AircraftProfile, path: [RouteWaypoint], originElevationFt: Int, destinationElevationFt: Int,
                cruiseFt: Int? = nil, payloadKg: Double? = nil, alternate: AlternateAirport? = nil,
                extraFuelKg: Double = 0, rules: FlightRules = .ifr, windComponentKt: Double = 0, minimumSafe: [TerrainSample] = []) {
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
        self.minimumSafe = minimumSafe
    }

    public init(aircraft: AircraftProfile, route: RouteOption, originElevationFt: Int, destinationElevationFt: Int,
                cruiseFt: Int? = nil, payloadKg: Double? = nil, alternate: AlternateAirport? = nil, extraFuelKg: Double = 0,
                windComponentKt: Double = 0, minimumSafe: [TerrainSample] = []) {
        self.init(aircraft: aircraft, path: route.fullPath, originElevationFt: originElevationFt,
                  destinationElevationFt: destinationElevationFt, cruiseFt: cruiseFt, payloadKg: payloadKg,
                  alternate: alternate, extraFuelKg: extraFuelKg, windComponentKt: windComponentKt, minimumSafe: minimumSafe)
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
        /// `bend`: cambio de pendiente sin punto (por ejemplo, donde se nivela por una restricción).
        case origin, waypoint, topOfClimb, topOfDescent, destination, bend
    }
    public var distanceNm: Double
    public var altitudeFt: Int
    public var label: String
    public var kind: Kind
    /// Restricción del punto para el gráfico ("≥6000", "≤FL100"), si la hay.
    public var restriction: String? = nil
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
    /// Altura mínima segura a lo largo del recorrido, para dibujarla en el perfil.
    public var minimumSafe: [TerrainSample] = []

    public var cruiseFL: Int { geometry.cruiseFt / 100 }
    /// Altura que pide el perfil a esa distancia de la salida (interpolada entre puntos).
    public func plannedAltitudeFt(atNm d: Double) -> Double {
        guard let first = profile.first, let last = profile.last else { return 0 }
        if d <= first.distanceNm { return Double(first.altitudeFt) }
        if d >= last.distanceNm { return Double(last.altitudeFt) }
        for (a, b) in zip(profile, profile.dropFirst()) where d >= a.distanceNm && d <= b.distanceNm {
            let span = b.distanceNm - a.distanceNm
            let t = span > 0 ? (d - a.distanceNm) / span : 0
            return Double(a.altitudeFt) + t * Double(b.altitudeFt - a.altitudeFt)
        }
        return Double(last.altitudeFt)
    }

    /// Dónde termina el ascenso, en NM desde la salida (según el perfil, con restricciones).
    public var topOfClimbNm: Double { profile.first { $0.kind == .topOfClimb }?.distanceNm ?? geometry.climbNm }
    /// Dónde empieza el descenso, en NM antes del destino.
    public var topOfDescentNm: Double {
        (profile.first { $0.kind == .topOfDescent }).map { distanceNm - $0.distanceNm } ?? geometry.descentNm
    }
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
        var suggested = suggestCruise(distanceNm: distance, trueCourse: course, aircraft: ac,
                                      originElevationFt: e1, destinationElevationFt: e2, rules: input.rules)
        // El nivel sugerido no queda por debajo de lo que piden los procedimientos ("FL240 o más")
        // ni de la altura mínima segura del tramo de crucero, si el avión llega.
        let first = geometry(distanceNm: distance, cruiseFt: suggested, aircraft: ac, originElevationFt: e1, destinationElevationFt: e2)
        let terrain = input.minimumSafe
            .filter { $0.distanceNm >= first.climbNm && $0.distanceNm <= distance - first.descentNm }
            .map(\.minimumSafeFt).max() ?? 0
        let procedures = input.path.compactMap { $0.restriction?.lowerFt }.max() ?? 0
        if max(terrain, procedures) > suggested,
           let higher = validLevels(trueCourse: course, rules: input.rules, upToFt: ac.ceilingFt).first(where: { $0 >= max(terrain, procedures) }) {
            suggested = higher
        }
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

        let vertical = profile(path: input.path, geometry: geo, originElevationFt: e1, destinationElevationFt: e2)
        warnings += vertical.warnings
        warnings += terrainWarnings(input.minimumSafe, geometry: geo, rules: input.rules, course: course, ceilingFt: ac.ceilingFt)

        return FlightPlanResult(
            aircraft: ac, distanceNm: distance, trueCourse: course, suggestedCruiseFt: suggested,
            geometry: geo,
            flightMinutes: geo.climbMinutes + geo.cruiseMinutes + geo.descentMinutes + ac.approachMinutes,
            fuel: fuel, weights: weights, alternate: input.alternate,
            profile: vertical.points,
            windComponentKt: wind,
            warnings: warnings,
            minimumSafe: input.minimumSafe
        )
    }

    // MARK: Terreno

    /// Avisa si el crucero queda por debajo de la altura mínima segura (MORA) de la zona.
    static func terrainWarnings(_ samples: [TerrainSample], geometry g: VerticalGeometry, rules: FlightRules, course: Double,
                                ceilingFt: Int) -> [String] {
        let cruise = samples.filter { $0.distanceNm >= g.climbNm && $0.distanceNm <= g.distanceNm - g.descentNm }
        guard let worst = cruise.max(by: { $0.minimumSafeFt < $1.minimumSafeFt }), worst.minimumSafeFt > g.cruiseFt else { return [] }
        let start = "A \(Int(worst.distanceNm)) NM de la salida la altura mínima segura es \(thousands(worst.minimumSafeFt)) ft (terreno alto) y el crucero va a \(thousands(g.cruiseFt)) ft"
        guard let safe = validLevels(trueCourse: course, rules: rules, upToFt: ceilingFt).first(where: { $0 >= worst.minimumSafeFt }) else {
            return [start + ": este avión no llega tan alto (techo \(thousands(ceilingFt)) ft). Elegí otra ruta u otro avión."]
        }
        return [start + ": subí a \(safe >= 18_000 ? "FL\(safe / 100)" : "\(thousands(safe)) ft") o cambiá la ruta."]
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

    /// Perfil vertical punto por punto. Respeta las restricciones de la salida y la llegada:
    /// con "o menos" se nivela antes (o se baja antes); con "o más" se sube con más pendiente
    /// (o se baja más tarde) y se avisa.
    static func profile(path: [RouteWaypoint], geometry g: VerticalGeometry, originElevationFt e1: Int,
                        destinationElevationFt e2: Int) -> (points: [ProfilePoint], warnings: [String]) {
        guard let first = path.first, path.count >= 2 else { return ([], []) }
        let total = g.distanceNm
        var dists: [Double] = [0]
        for (a, b) in zip(path, path.dropFirst()) { dists.append(dists.last! + Geo.distanceNm(a.coordinate, b.coordinate)) }
        dists[dists.count - 1] = total
        let cruise = Double(g.cruiseFt)
        let start = Double(e1), end = Double(e2)
        let climbRate = g.climbNm > 0 ? (cruise - start) / g.climbNm : 1e9      // pies por NM
        let descentRate = g.descentNm > 0 ? (cruise - end) / g.descentNm : 1e9

        struct Limit { let index: Int; let d: Double; let lower: Double?; let upper: Double? }
        var climbLimits: [Limit] = [], descentLimits: [Limit] = []
        for (i, wp) in path.enumerated() where i > 0 && i < path.count - 1 {
            guard let r = wp.restriction, r.lowerFt != nil || r.upperFt != nil else { continue }
            let limit = Limit(index: i, d: dists[i], lower: r.lowerFt.map(Double.init), upper: r.upperFt.map(Double.init))
            if dists[i] <= total / 2 { climbLimits.append(limit) } else { descentLimits.append(limit) }
        }

        // Ascenso y descenso respetando los "o menos".
        func climb(_ d: Double) -> Double {
            var a = start + climbRate * d
            for k in climbLimits { if let u = k.upper { a = min(a, u + climbRate * max(0, d - k.d)) } }
            return a
        }
        func descent(_ d: Double) -> Double {
            var a = end + descentRate * (total - d)
            for k in descentLimits { if let u = k.upper { a = min(a, u + descentRate * max(0, k.d - d)) } }
            return a
        }
        func altitude(_ d: Double) -> Double {
            if d <= 0 { return start }
            if d >= total { return end }
            var a = min(cruise, climb(d), descent(d))
            // Los "o más": se llega con el doble de pendiente y no se baja de ahí en esa mitad del vuelo.
            if d <= total / 2 {
                for k in climbLimits { if let l = k.lower { a = max(a, d >= k.d ? l : l - 2 * climbRate * (k.d - d)) } }
            } else {
                for k in descentLimits { if let l = k.lower { a = max(a, d <= k.d ? l : l - 2 * descentRate * (d - k.d)) } }
            }
            return min(a, cruise)
        }

        var warnings: [String] = []
        for k in climbLimits {
            let r = path[k.index].restriction!
            if let l = k.lower, min(cruise, climb(k.d)) < l - 200 {
                warnings.append("La salida pide pasar \(path[k.index].ident) a \(r.text): hay que subir con más pendiente que la normal.")
            }
        }
        for k in descentLimits {
            let r = path[k.index].restriction!
            let normal = min(cruise, end + descentRate * (total - k.d))
            if let l = k.lower, min(normal, descent(k.d)) < l - 200 {
                warnings.append("La llegada pide pasar \(path[k.index].ident) a \(r.text): empezá a bajar un poco más tarde.")
            } else if let u = k.upper, normal > u + 500 {
                warnings.append("Para pasar \(path[k.index].ident) a \(r.text) hay que empezar a bajar antes de lo normal (ya está en el perfil).")
            }
        }

        // Muestras para encontrar TOC, TOD y los cambios de pendiente.
        let step = max(0.5, total / 600)
        let count = max(2, Int((total / step).rounded(.up)))
        let samples = (0...count).map { i -> (Double, Double) in
            let d = min(total, Double(i) * total / Double(count))
            return (d, altitude(d))
        }
        let top = samples.map(\.1).max() ?? cruise
        let tocIndex = samples.firstIndex { $0.1 >= top - 1 } ?? 0
        let todIndex = samples.lastIndex { $0.1 >= top - 1 } ?? samples.count - 1

        var points = [ProfilePoint(distanceNm: 0, altitudeFt: e1, label: first.ident, kind: .origin)]
        for (i, wp) in path.enumerated().dropFirst() {
            let last = i == path.count - 1
            points.append(ProfilePoint(distanceNm: dists[i], altitudeFt: last ? e2 : Int(altitude(dists[i]).rounded()),
                                       label: wp.ident, kind: last ? .destination : .waypoint,
                                       restriction: last ? nil : wp.restriction?.shortText))
        }
        points.append(ProfilePoint(distanceNm: samples[tocIndex].0, altitudeFt: Int(top.rounded()), label: "TOC", kind: .topOfClimb))
        points.append(ProfilePoint(distanceNm: samples[todIndex].0, altitudeFt: Int(top.rounded()), label: "TOD", kind: .topOfDescent))
        for i in 1..<(samples.count - 1) where i != tocIndex && i != todIndex {
            let before = samples[i].1 - samples[i - 1].1
            let after = samples[i + 1].1 - samples[i].1
            if abs(before - after) > 5 {
                points.append(ProfilePoint(distanceNm: samples[i].0, altitudeFt: Int(samples[i].1.rounded()), label: "", kind: .bend))
            }
        }
        return (points.sorted { $0.distanceNm < $1.distanceNm }, warnings)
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
