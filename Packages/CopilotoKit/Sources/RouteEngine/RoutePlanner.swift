import Foundation
import NavData
import NavIndex

/// Un punto de la ruta.
public struct RouteWaypoint: Hashable, Sendable {
    public var ident: String
    public var region: String
    public var coordinate: Coordinate
    /// Altura o velocidad que pide la salida o la llegada en este punto.
    public var restriction: Restriction?

    public init(ident: String, region: String, coordinate: Coordinate, restriction: Restriction? = nil) {
        self.ident = ident
        self.region = region
        self.coordinate = coordinate
        self.restriction = restriction
    }
}

/// Salida (SID) o llegada (STAR) elegida, con el punto donde empalma con las aerovías.
public struct RouteProcedure: Hashable, Sendable {
    public var ident: String
    /// Transición en ruta, si el procedimiento tiene varias.
    public var transition: String?
    /// Pistas que usa ("13", "31").
    public var runways: [String]
    /// Último punto de la salida o primero de la llegada.
    public var fix: RouteWaypoint

    public init(ident: String, transition: String?, runways: [String], fix: RouteWaypoint) {
        self.ident = ident
        self.transition = transition
        self.runways = runways
        self.fix = fix
    }
}

/// Un tramo de la ruta en ruta: por una aerovía o directo.
public struct RouteStep: Hashable, Sendable {
    /// Nombre de la aerovía, o `nil` si es directo (DCT).
    public var airway: String?
    public var to: RouteWaypoint

    public init(airway: String?, to: RouteWaypoint) {
        self.airway = airway
        self.to = to
    }
}

/// Una ruta completa de aeropuerto a aeropuerto.
public struct RouteOption: Hashable, Sendable, Identifiable {
    public var origin: RouteWaypoint
    public var destination: RouteWaypoint
    public var sid: RouteProcedure?
    public var star: RouteProcedure?
    /// Primer punto en ruta (el final de la salida).
    public var start: RouteWaypoint
    public var steps: [RouteStep]
    /// Distancia en millas náuticas, de aeropuerto a aeropuerto, por los puntos de la salida y la llegada.
    public var distanceNm: Double
    /// Puntos de la salida publicada (con sus restricciones), del primero al punto de empalme.
    public var departurePoints: [RouteWaypoint] = []
    /// Puntos de la llegada publicada, del punto de empalme al último.
    public var arrivalPoints: [RouteWaypoint] = []
    /// La ruta en formato OACI (casilla 15 del plan de vuelo), por ejemplo "ATOV3B ATOVO UW10 DORVO DORV1A".
    public var routeString: String
    public var airwayChanges: Int

    public var id: String { routeString }

    public init(origin: RouteWaypoint, destination: RouteWaypoint, sid: RouteProcedure?, star: RouteProcedure?, start: RouteWaypoint,
                steps: [RouteStep], distanceNm: Double, routeString: String, airwayChanges: Int,
                departurePoints: [RouteWaypoint] = [], arrivalPoints: [RouteWaypoint] = []) {
        self.origin = origin
        self.destination = destination
        self.sid = sid
        self.star = star
        self.start = start
        self.steps = steps
        self.distanceNm = distanceNm
        self.routeString = routeString
        self.airwayChanges = airwayChanges
        self.departurePoints = departurePoints
        self.arrivalPoints = arrivalPoints
    }

    /// Los puntos en ruta (sin el detalle de la salida y la llegada), como los pide el .fms.
    public var waypoints: [RouteWaypoint] {
        [origin, start] + steps.map(\.to) + [destination]
    }

    /// Todos los puntos que se vuelan, con la salida y la llegada completas: para el mapa y el perfil.
    public var fullPath: [RouteWaypoint] {
        var result: [RouteWaypoint] = []
        func add(_ wp: RouteWaypoint) {
            if let last = result.last, last.ident == wp.ident {
                var merged = wp
                if merged.restriction == nil { merged.restriction = last.restriction }
                result[result.count - 1] = merged
            } else {
                result.append(wp)
            }
        }
        add(origin)
        departurePoints.forEach(add)
        add(start)
        steps.forEach { add($0.to) }
        arrivalPoints.forEach(add)
        add(destination)
        return result
    }

    /// Aerovías usadas, en orden y sin repetir.
    public var airways: [String] {
        var seen: [String] = []
        for s in steps { if let a = s.airway, seen.last != a { seen.append(a) } }
        return seen
    }
}

public struct RouteRequest: Sendable {
    public var origin: String
    public var destination: String
    public var departureRunway: String?
    public var arrivalRunway: String?
    /// Nivel de crucero (350 = FL350). Decide si se prefieren aerovías altas o bajas.
    public var cruiseFL: Int
    /// Cuántas rutas distintas devolver.
    public var alternatives: Int

    public init(origin: String, destination: String, departureRunway: String? = nil, arrivalRunway: String? = nil, cruiseFL: Int = 350, alternatives: Int = 3) {
        self.origin = origin
        self.destination = destination
        self.departureRunway = departureRunway
        self.arrivalRunway = arrivalRunway
        self.cruiseFL = cruiseFL
        self.alternatives = alternatives
    }
}

public enum RouteError: Error, Equatable, CustomStringConvertible {
    case unknownAirport(String)
    case noRoute(String, String)

    public var description: String {
        switch self {
        case .unknownAirport(let code): return "No encontré el aeropuerto \(code)."
        case .noRoute(let a, let b): return "No encontré una ruta por aerovías de \(a) a \(b)."
        }
    }
}

/// Arma rutas por aerovías entre dos aeropuertos, sin IA: elige salida y llegada publicadas
/// cuando las hay, busca el camino más corto por la red (A*) y propone alternativas distintas.
public final class RoutePlanner: Sendable {
    let index: NavIndex
    let graph: AirwayGraph
    let procedures: @Sendable (String) -> AirportProcedures?

    /// Penalidad por cambiar de aerovía, en NM: prefiere rutas simples aunque sean un poco más largas.
    static let airwayChangePenalty = 12.0

    public init(index: NavIndex, graph: AirwayGraph, procedures: @escaping @Sendable (String) -> AirportProcedures?) {
        self.index = index
        self.graph = graph
        self.procedures = procedures
    }

    /// Lee las salidas y llegadas de los archivos CIFP de X-Plane (`CIFP/<ICAO>.dat`).
    public convenience init(index: NavIndex, graph: AirwayGraph, source: NavDataSource) {
        self.init(index: index, graph: graph) { icao in
            guard let data = try? Data(contentsOf: source.cifpFile(icao: icao), options: .mappedIfSafe) else { return nil }
            return CIFPParser.parse(data, icao: icao)
        }
    }

    /// Un extremo de la búsqueda: un nodo del grafo con su costo desde (o hasta) el aeropuerto.
    struct Endpoint {
        var node: Int
        var cost: Double
        var procedure: RouteProcedure?
        /// Punto de la salida o llegada que no está en ninguna aerovía: se une directo con `node`.
        var connector: RouteWaypoint?
    }

    public func routes(_ request: RouteRequest) throws -> [RouteOption] {
        guard let origin = try index.airport(request.origin.uppercased()), let oc = origin.coordinate else {
            throw RouteError.unknownAirport(request.origin)
        }
        guard let destination = try index.airport(request.destination.uppercased()), let dc = destination.coordinate else {
            throw RouteError.unknownAirport(request.destination)
        }
        let originWP = RouteWaypoint(ident: origin.ident, region: origin.region ?? "", coordinate: oc)
        let destWP = RouteWaypoint(ident: destination.ident, region: destination.region ?? "", coordinate: dc)

        let depProcs = procedures(origin.ident)
        let arrProcs = procedures(destination.ident)
        var departures = endpoints(airport: originWP, procedures: depProcs, kind: .sid, runway: request.departureRunway)
        var arrivals = endpoints(airport: destWP, procedures: arrProcs, kind: .star, runway: request.arrivalRunway)
        guard !departures.isEmpty, !arrivals.isEmpty else { throw RouteError.noRoute(origin.ident, destination.ident) }

        var options: [RouteOption] = []
        var penalties: [Int64: Double] = [:]
        var attempts = 0
        while options.count < request.alternatives, attempts < request.alternatives * 3 {
            attempts += 1
            guard let found = search(from: departures, to: arrivals, goal: dc, cruiseFL: request.cruiseFL, penalties: penalties) else { break }
            var option = build(found, origin: originWP, destination: destWP)
            addProcedurePoints(&option, departure: depProcs, arrival: arrProcs, request: request)
            if !options.contains(where: { $0.routeString == option.routeString }) {
                options.append(option)
            }
            // Para la próxima: encarecer lo usado, así sale una ruta realmente distinta.
            for (a, b) in zip(found.path, found.path.dropFirst()) {
                penalties[Self.edgeKey(a.node, b.node), default: 1] *= 1.8
                penalties[Self.edgeKey(b.node, a.node), default: 1] *= 1.8
            }
            if let i = departures.firstIndex(where: { $0.node == found.start.node && $0.procedure == found.start.procedure }) {
                departures[i].cost += 25
            }
            if let i = arrivals.firstIndex(where: { $0.node == found.end.node && $0.procedure == found.end.procedure }) {
                arrivals[i].cost += 25
            }
        }
        guard !options.isEmpty else { throw RouteError.noRoute(origin.ident, destination.ident) }
        return options
    }

    static func edgeKey(_ a: Int, _ b: Int) -> Int64 { Int64(a) << 32 | Int64(b) }

    // MARK: Salidas y llegadas

    func endpoints(airport: RouteWaypoint, procedures procs: AirportProcedures?, kind: Procedure.Kind, runway: String?) -> [Endpoint] {
        var result: [Endpoint] = []
        if let procs {
            var list = kind == .sid ? procs.sids : procs.stars
            if let runway {
                let filtered = list.filter { Self.serves($0, runway: runway) }
                if !filtered.isEmpty { list = filtered }
            }
            for p in list {
                for (transition, ident, region) in Self.junctions(of: p, kind: kind) {
                    guard let point = try? index.waypoint(ident: ident, region: region) else { continue }
                    let wp = RouteWaypoint(ident: ident, region: region ?? point.region, coordinate: point.coordinate)
                    let choice = RouteProcedure(
                        ident: p.ident,
                        transition: transition,
                        runways: p.transitions.filter { $0.hasPrefix("RW") }.map { String($0.dropFirst(2)) },
                        fix: wp
                    )
                    // La salida o llegada no es recta: se cuenta un 10 % más que la línea directa.
                    let procCost = Geo.distanceNm(airport.coordinate, wp.coordinate) * 1.1
                    if let n = graph.node(ident: wp.ident, region: wp.region) {
                        result.append(Endpoint(node: n, cost: procCost, procedure: choice, connector: nil))
                    } else {
                        for near in graph.nodes(near: wp.coordinate, radiusNm: 40, limit: 3) {
                            result.append(Endpoint(node: near.index, cost: procCost + near.distanceNm * 1.2, procedure: choice, connector: wp))
                        }
                    }
                }
            }
        }
        if result.isEmpty {
            // Sin procedimientos publicados: directo a las aerovías más cercanas.
            for near in graph.nodes(near: airport.coordinate, radiusNm: 60, limit: 6) {
                result.append(Endpoint(node: near.index, cost: near.distanceNm * 1.2 + 10, procedure: nil, connector: nil))
            }
        }
        return result
    }

    /// Si el procedimiento sirve para esa pista. "RW13B" sirve para 13L, 13C y 13R;
    /// un procedimiento sin transiciones de pista sirve para todas.
    static func serves(_ p: Procedure, runway: String) -> Bool {
        let runwayTransitions = p.transitions.filter { $0.hasPrefix("RW") }
        if runwayTransitions.isEmpty { return true }
        let wanted = "RW" + runway.uppercased()
        let both = "RW" + runway.prefix(2) + "B"
        return runwayTransitions.contains { $0 == wanted || $0 == both }
    }

    /// Dónde empalma un procedimiento con las aerovías: el último punto de cada transición en ruta
    /// de una salida, o el primero de cada transición en ruta de una llegada. Si no tiene, el tramo común.
    static func junctions(of p: Procedure, kind: Procedure.Kind) -> [(String?, String, String?)] {
        func isRunway(_ t: String) -> Bool { t.hasPrefix("RW") }
        func isCommon(_ t: String) -> Bool { t.isEmpty || t == "ALL" }
        func pick(_ legs: [ProcedureLeg]) -> ProcedureLeg? {
            let withFix = legs.filter { ($0.fix ?? "").isEmpty == false }
            return kind == .sid ? withFix.last : withFix.first
        }
        let enroute = p.transitions.filter { !isRunway($0) && !isCommon($0) }
        var result: [(String?, String, String?)] = []
        for t in enroute {
            if let leg = pick(p.legs(forTransition: t)), let fix = leg.fix {
                result.append((t, fix, leg.fixRegion))
            }
        }
        if result.isEmpty {
            let common = p.legs.filter { isCommon($0.transition) }
            let source = common.isEmpty ? p.legs : common
            if let leg = pick(source), let fix = leg.fix {
                result.append((nil, fix, leg.fixRegion))
            }
        }
        return result
    }

    // MARK: Búsqueda A*

    struct State: Hashable {
        var node: Int
        var airway: Int32  // -1: todavía sin aerovía
    }

    struct Found {
        var path: [State]
        var start: Endpoint
        var end: Endpoint
    }

    func search(from starts: [Endpoint], to ends: [Endpoint], goal: Coordinate, cruiseFL: Int, penalties: [Int64: Double]) -> Found? {
        var targets: [Int: [Endpoint]] = [:]
        for e in ends { targets[e.node, default: []].append(e) }

        var heap = MinHeap()
        var best: [State: Double] = [:]
        var parent: [State: State] = [:]
        var origin: [State: Endpoint] = [:]

        func h(_ n: Int) -> Double { Geo.distanceNm(graph.nodes[n].coordinate, goal) }

        for s in starts {
            let st = State(node: s.node, airway: -1)
            if s.cost < best[st] ?? .infinity {
                best[st] = s.cost
                origin[st] = s
                heap.push(s.cost + h(s.node), st)
            }
        }

        var bestGoal: (cost: Double, state: State, end: Endpoint)?
        var expanded = 0
        while let (f, state) = heap.pop() {
            if let bg = bestGoal, f >= bg.cost { break }
            guard let g = best[state], f - h(state.node) <= g + 1e-6 else { continue }
            expanded += 1
            if expanded > 500_000 { break }

            if let endList = targets[state.node] {
                for e in endList where g + e.cost < bestGoal?.cost ?? .infinity {
                    bestGoal = (g + e.cost, state, e)
                }
            }

            for edge in graph.edges[state.node] {
                let to = Int(edge.to)
                var cost = Double(edge.distanceNm)
                if cruiseFL >= 250, !edge.isHigh { cost *= 1.12 }
                if cruiseFL < 200, edge.isHigh { cost *= 1.3 }
                if edge.topFL > 0, cruiseFL > Int(edge.topFL) { cost *= 1.5 }
                if let p = penalties[Self.edgeKey(state.node, to)] { cost *= p }
                // Si el tramo sigue por la misma aerovía, no hay cambio.
                let names = edge.airways.contains(state.airway) ? [state.airway] : edge.airways
                for a in names {
                    let change = (state.airway != -1 && state.airway != a) ? Self.airwayChangePenalty : 0
                    let next = State(node: to, airway: a)
                    let ng = g + cost + change
                    if ng < best[next] ?? .infinity {
                        best[next] = ng
                        parent[next] = state
                        heap.push(ng + h(to), next)
                    }
                }
            }
        }

        guard let goalState = bestGoal else { return nil }
        var path = [goalState.state]
        var cur = goalState.state
        while let p = parent[cur] {
            path.append(p)
            cur = p
        }
        path.reverse()
        guard let start = origin[path[0]] else { return nil }
        return Found(path: path, start: start, end: goalState.end)
    }

    // MARK: Armar el resultado

    func build(_ found: Found, origin: RouteWaypoint, destination: RouteWaypoint) -> RouteOption {
        func wp(_ n: Int) -> RouteWaypoint {
            let node = graph.nodes[n]
            return RouteWaypoint(ident: node.ident, region: node.region, coordinate: node.coordinate)
        }
        var steps: [RouteStep] = []
        let firstNode = wp(found.path[0].node)
        let start: RouteWaypoint
        if let connector = found.start.connector {
            start = connector
            steps.append(RouteStep(airway: nil, to: firstNode))
        } else {
            start = found.start.procedure?.fix ?? firstNode
        }
        for st in found.path.dropFirst() {
            steps.append(RouteStep(airway: st.airway >= 0 ? graph.airwayName(st.airway) : nil, to: wp(st.node)))
        }
        if let connector = found.end.connector {
            steps.append(RouteStep(airway: nil, to: connector))
        }

        var distance = Geo.distanceNm(origin.coordinate, start.coordinate)
        var previous = start
        for s in steps {
            distance += Geo.distanceNm(previous.coordinate, s.to.coordinate)
            previous = s.to
        }
        distance += Geo.distanceNm(previous.coordinate, destination.coordinate)

        var option = RouteOption(
            origin: origin, destination: destination,
            sid: found.start.procedure, star: found.end.procedure,
            start: start, steps: steps, distanceNm: distance, routeString: "", airwayChanges: 0
        )
        option.airwayChanges = max(0, option.airways.count - 1)
        option.routeString = Self.routeString(option)
        return option
    }

    /// Agrega los puntos de la salida y la llegada elegidas, y recalcula la distancia con ellos.
    func addProcedurePoints(_ option: inout RouteOption, departure: AirportProcedures?, arrival: AirportProcedures?, request: RouteRequest) {
        func resolve(_ ident: String, _ region: String?) -> RouteWaypoint? {
            guard let p = try? index.waypoint(ident: ident, region: region) else { return nil }
            return RouteWaypoint(ident: ident, region: region ?? p.region, coordinate: p.coordinate)
        }
        if let sid = option.sid, let p = departure?.sids.first(where: { $0.ident == sid.ident }) {
            let legs = ProcedurePath.legs(of: p, runway: request.departureRunway, transition: sid.transition)
            option.departurePoints = ProcedurePath.waypoints(legs, resolve: resolve)
        }
        if let star = option.star, let p = arrival?.stars.first(where: { $0.ident == star.ident }) {
            let legs = ProcedurePath.legs(of: p, runway: request.arrivalRunway, transition: star.transition)
            option.arrivalPoints = ProcedurePath.waypoints(legs, resolve: resolve)
        }
        if !option.departurePoints.isEmpty || !option.arrivalPoints.isEmpty {
            let path = option.fullPath
            option.distanceNm = zip(path, path.dropFirst()).reduce(0) { $0 + Geo.distanceNm($1.0.coordinate, $1.1.coordinate) }
        }
    }

    /// "ATOV3B ATOVO UW10 DORVO DORV1A": salida, punto de salida, y por cada aerovía su último punto.
    static func routeString(_ r: RouteOption) -> String {
        var parts: [String] = []
        if let sid = r.sid { parts.append(sid.ident) }
        parts.append(r.start.ident)
        var i = 0
        while i < r.steps.count {
            let airway = r.steps[i].airway
            var j = i
            while j + 1 < r.steps.count, r.steps[j + 1].airway == airway, airway != nil { j += 1 }
            parts.append(airway ?? "DCT")
            parts.append(r.steps[j].to.ident)
            i = j + 1
        }
        if let star = r.star { parts.append(star.ident) }
        return parts.joined(separator: " ")
    }
}

/// Cola de prioridad mínima simple para A*.
struct MinHeap {
    private var items: [(Double, RoutePlanner.State)] = []

    mutating func push(_ priority: Double, _ state: RoutePlanner.State) {
        items.append((priority, state))
        var i = items.count - 1
        while i > 0 {
            let p = (i - 1) / 2
            if items[p].0 <= items[i].0 { break }
            items.swapAt(p, i)
            i = p
        }
    }

    mutating func pop() -> (Double, RoutePlanner.State)? {
        guard !items.isEmpty else { return nil }
        items.swapAt(0, items.count - 1)
        let top = items.removeLast()
        var i = 0
        while true {
            let l = 2 * i + 1, r = l + 1
            var m = i
            if l < items.count, items[l].0 < items[m].0 { m = l }
            if r < items.count, items[r].0 < items[m].0 { m = r }
            if m == i { break }
            items.swapAt(i, m)
            i = m
        }
        return top
    }
}
