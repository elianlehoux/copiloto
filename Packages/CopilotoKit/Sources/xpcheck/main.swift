import Foundation
import NavData
import NavIndex
import PlanEngine
import RouteEngine
import Weather
import XPlaneBridge

// Pruebas de concepto de la fase 0, desde la Terminal.
//
//   swift run xpcheck datos "/Users/vos/X-Plane 12" [--aeropuerto SABE]
//   swift run xpcheck xplane [--puerto 8086]

let usage = """
Uso:
  xpcheck datos <carpeta de X-Plane 12> [--aeropuerto SABE]
      Lee los datos de navegación (puntos, aerovías, procedimientos y ciclo AIRAC).
  xpcheck aeropuertos <carpeta de X-Plane 12> [--aeropuerto SABE]
      Lee radioayudas y aeropuertos (pistas, puestos, frecuencias).
  xpcheck indice <carpeta de X-Plane 12> [--salida archivo] [--forzar] [--buscar texto]
      Arma el índice de búsqueda y mapa, y mide qué tan rápido responde.
  xpcheck ruta <carpeta de X-Plane 12> <origen> <destino> [--nivel 350] [--pista-salida 13] [--pista-llegada 18] [--alternativas 3] [--por VIC,PAR] [--avion B738|A333|C172] [--carga kg] [--fms archivo] [--indice archivo]
      Arma rutas por aerovías sin IA y el plan de la primera: nivel, perfil, combustible y pesos.
  xpcheck xplane [--puerto 8086]
      Se conecta a X-Plane abierto y muestra la versión y la posición del avión.
  xpcheck clima <OACI> [<OACI>…] [--en-horas 1.5]
      METAR y pronóstico (TAF) de aviationweather.gov para dentro de N horas.
"""

func runWeather(_ args: [String]) async -> Int32 {
    var icaos: [String] = []
    var i = 0
    while i < args.count {
        if args[i].hasPrefix("--") { i += 2; continue }
        icaos.append(args[i].uppercased())
        i += 1
    }
    guard !icaos.isEmpty else { print(usage); return 2 }
    let hours = option("--en-horas", in: args).flatMap(Double.init) ?? 1
    let at = Date().addingTimeInterval(hours * 3_600)
    let client = WeatherClient()
    do {
        let metars = try await client.metars(for: icaos)
        let tafs = try await client.tafs(for: icaos)
        for icao in icaos {
            print("\n\(icao)")
            if let m = metars[icao] { print("  Ahora: \(m.summary) [\(m.flightCategory ?? "?")]") } else { print("  Sin METAR") }
            guard let t = tafs[icao] else { print("  Sin TAF"); continue }
            let c = t.conditions(at: at)
            print("  En \(hours) h: \(c.main?.summary ?? "fuera del pronóstico") [\(t.worstCategory(at: at)?.code ?? "?")]")
            for p in c.possible { print("  Puede haber\(p.probability.map { " (\($0) %)" } ?? ""): \(p.summary) [\(p.category.code)]") }
            print("  \(t.raw)")
        }
        return 0
    } catch {
        print("✗ \(error)")
        return 1
    }
}

func option(_ name: String, in args: [String]) -> String? {
    guard let index = args.firstIndex(of: name), index + 1 < args.count else { return nil }
    return args[index + 1]
}

func format(_ value: Int) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.groupingSeparator = "."
    formatter.usesGroupingSeparator = true
    return formatter.string(from: NSNumber(value: value)) ?? String(value)
}

func seconds(_ value: Double) -> String {
    String(format: "%.2f s", value)
}

func runNavData(_ args: [String]) -> Int32 {
    guard let path = args.first(where: { !$0.hasPrefix("--") }) else {
        print(usage)
        return 2
    }
    let airport = (option("--aeropuerto", in: args) ?? "SABE").uppercased()
    let root = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    print("Datos de navegación en \(root.path)\n")

    do {
        let report = try NavDataProbe.run(xplaneRoot: root, airport: airport)
        let origin = report.source.origin == .custom ? "Custom Data (datos actualizados)" : "Resources/default data (los que trae X-Plane)"
        print("✓ Fuente: \(origin)")
        print("✓ Ciclo AIRAC: \(report.cycle ?? "sin dato")\(report.cycleInfo.map { " (cycle_info.txt: \($0))" } ?? "")")
        print("✓ Puntos: \(format(report.fixes.count)) (\(format(report.enrouteFixCount)) en ruta), formato \(report.fixFormatVersion.map(String.init) ?? "?"), \(seconds(report.fixesSeconds))")
        if report.fixesSkipped > 0 { print("  ⚠︎ \(format(report.fixesSkipped)) líneas de puntos sin leer") }
        print("✓ Aerovías: \(format(report.airwayCount)) en \(format(report.airwaySegments.count)) tramos, \(seconds(report.airwaysSeconds))")
        if report.airwaysSkipped > 0 { print("  ⚠︎ \(format(report.airwaysSkipped)) líneas de aerovías sin leer") }
        print("✓ Aeropuertos con procedimientos: \(format(report.cifpAirportCount))")

        guard let procedures = report.airport else {
            print("✗ No hay archivo de procedimientos para \(airport)")
            return 1
        }
        print("✓ \(airport): \(procedures.sids.count) salidas (SID), \(procedures.stars.count) llegadas (STAR), \(procedures.approaches.count) aproximaciones, \(procedures.runways.count) pistas, \(seconds(report.cifpSeconds))")
        if let sid = procedures.sids.first {
            let runways = sid.runwayTransitions.joined(separator: ", ")
            print("  Ejemplo de SID: \(sid.ident) (\(runways.isEmpty ? "sin pista" : runways)), \(sid.legs.count) tramos")
        }
        if procedures.skippedCount > 0 { print("  ⚠︎ \(procedures.skippedCount) líneas de procedimientos sin leer") }
        print("\nPrueba de datos: OK")
        return 0
    } catch {
        print("✗ \(error)")
        return 1
    }
}

func runAirports(_ args: [String]) -> Int32 {
    guard let path = args.first(where: { !$0.hasPrefix("--") }) else {
        print(usage)
        return 2
    }
    let wanted = (option("--aeropuerto", in: args) ?? "SABE").uppercased()
    let root = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    let clock = ContinuousClock()
    do {
        let source = try NavDataLocator.locate(xplaneRoot: root)
        var navaids: ParseResult<Navaid>!
        let navTime = try clock.measure { navaids = try NavaidParser.parse(contentsOf: source.navaidFile) }
        let counts = Dictionary(grouping: navaids.items, by: \.kind).mapValues(\.count)
        print("✓ Radioayudas: \(format(navaids.items.count)) (VOR \(format(counts[.vor] ?? 0)), NDB \(format(counts[.ndb] ?? 0)), ILS \(format(counts[.localizer] ?? 0))), \(seconds(navTime.inSeconds))")
        if navaids.skippedCount > 0 { print("  ⚠︎ \(format(navaids.skippedCount)) líneas sin leer (FPAP, GLS y similares no se usan)") }

        let aptFile = NavDataLocator.globalAirportsFile(xplaneRoot: root)
        var airports: AirportParser.Result!
        let aptTime = try clock.measure { airports = try AirportParser.parse(contentsOf: aptFile) }
        let land = airports.airports.filter { $0.kind == .land }
        let paved = land.filter(\.hasPavedRunway)
        let ramps = airports.airports.reduce(0) { $0 + $1.ramps.count }
        print("✓ Aeropuertos: \(format(airports.airports.count)) (\(format(land.count)) con pista, \(format(paved.count)) pavimentados), \(format(ramps)) puestos, \(seconds(aptTime.inSeconds))")
        if airports.skippedCount > 0 { print("  ⚠︎ \(format(airports.skippedCount)) líneas sin leer, por ejemplo \(airports.skippedLines.prefix(5).map(String.init).joined(separator: ", "))") }

        guard let apt = airports.airports.first(where: { $0.ident == wanted || $0.icao == wanted }) else {
            print("✗ No encontré \(wanted) en apt.dat")
            return 1
        }
        print("✓ \(apt.ident) \(apt.name), \(apt.city ?? "?"), elevación \(apt.elevationFt) ft, altitud de transición \(apt.transitionAltitudeFt.map(String.init) ?? "?") ft")
        for rwy in apt.runways {
            print(String(format: "  Pista %@: %.0f m × %.0f m%@", rwy.name, rwy.lengthM, rwy.widthM, rwy.isPaved ? "" : " (sin pavimentar)"))
        }
        let jetRamps = apt.ramps.filter(\.acceptsJets)
        print("  Puestos: \(apt.ramps.count) (\(jetRamps.count) para jets), por ejemplo \(jetRamps.prefix(4).map(\.name).joined(separator: ", "))")
        for f in apt.frequencies.prefix(6) {
            print("  \(f.kind.spanishName): \(f.mhzText) \(f.name)")
        }
        print("\nPrueba de aeropuertos: OK")
        return 0
    } catch {
        print("✗ \(error)")
        return 1
    }
}

func runIndex(_ args: [String]) -> Int32 {
    guard let path = args.first(where: { !$0.hasPrefix("--") }) else {
        print(usage)
        return 2
    }
    let root = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    let output = URL(fileURLWithPath: ((option("--salida", in: args) ?? "~/Library/Caches/copiloto-xplane/indice.sqlite") as NSString).expandingTildeInPath)
    let clock = ContinuousClock()
    do {
        if NavIndex.isUpToDate(at: output, xplaneRoot: root), !args.contains("--forzar") {
            print("✓ El índice ya está al día: \(output.path)")
        } else {
            let start = clock.now
            let info = try NavIndex.build(xplaneRoot: root, to: output) { step in
                print("  \(step)… \(seconds((clock.now - start).inSeconds))")
            }
            print("✓ Índice armado en \(seconds((clock.now - start).inSeconds)): \(format(info.airportCount)) aeropuertos, \(format(info.navaidCount)) radioayudas, \(format(info.fixCount)) puntos, \(format(info.airwaySegmentCount)) tramos de aerovía")
            if info.unresolvedAirwaySegments > 0 {
                print("  ⚠︎ \(format(info.unresolvedAirwaySegments)) tramos de aerovía con extremos que no encontré")
            }
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: output.path)[.size] as? NSNumber)?.intValue ?? 0
        print("✓ Tamaño: \(format(size / 1_048_576)) MB")

        var opened: NavIndex!
        let openTime = try clock.measure { opened = try NavIndex(url: output) }
        print("✓ Abre en \(String(format: "%.1f ms", openTime.inSeconds * 1000)), ciclo \(opened.info.cycle ?? "?")")

        let queries = args.indices.filter { args[$0] == "--buscar" && $0 + 1 < args.count }.map { args[$0 + 1] }
        for q in queries.isEmpty ? ["SABE", "aeroparque", "cordoba", "ATOVO", "EZE"] : queries {
            var results: [NavPoint] = []
            let t = try clock.measure { results = try opened.search(q, limit: 5) }
            let list = results.map { "\($0.ident) (\($0.name.prefix(28)))" }.joined(separator: ", ")
            print("  Buscar «\(q)»: \(String(format: "%.1f ms", t.inSeconds * 1000)) → \(list.isEmpty ? "nada" : list)")
        }

        // Una vista típica del mapa: Buenos Aires–Córdoba.
        let box = GeoBox(minLatitude: -35.5, maxLatitude: -30.5, minLongitude: -65.5, maxLongitude: -57.5)
        var pts: [NavPoint] = []
        var lines: [AirwayLine] = []
        let mapTime = try clock.measure {
            pts = try opened.points(in: box, kinds: [.airport, .vor, .ndb, .fix], minRank: 10, limit: 800)
            lines = try opened.airways(in: box)
        }
        print("✓ Zona Buenos Aires–Córdoba: \(pts.count) puntos y \(lines.count) tramos en \(String(format: "%.1f ms", mapTime.inSeconds * 1000))")
        if let apt = try opened.airport("SABE") {
            print("✓ SABE desde el índice: \(apt.runways.count) pista, \(apt.ramps.count) puestos, \(apt.frequencies.count) frecuencias")
        }
        print("\nPrueba del índice: OK")
        return 0
    } catch {
        print("✗ \(error)")
        return 1
    }
}

func runRoute(_ args: [String]) async -> Int32 {
    let positional = args.enumerated().filter { i, a in
        !a.hasPrefix("--") && (i == 0 || !args[i - 1].hasPrefix("--"))
    }.map(\.element)
    guard positional.count >= 3 else {
        print(usage)
        return 2
    }
    let root = URL(fileURLWithPath: (positional[0] as NSString).expandingTildeInPath, isDirectory: true)
    let output = URL(fileURLWithPath: ((option("--indice", in: args) ?? "~/Library/Caches/copiloto-xplane/indice.sqlite") as NSString).expandingTildeInPath)
    let clock = ContinuousClock()
    do {
        if !NavIndex.isUpToDate(at: output, xplaneRoot: root) {
            let t = try clock.measure { _ = try NavIndex.build(xplaneRoot: root, to: output) }
            print("✓ Índice armado en \(seconds(t.inSeconds))")
        }
        let index = try NavIndex(url: output)
        let source = try NavDataLocator.locate(xplaneRoot: root)
        var graph: AirwayGraph!
        let graphTime = try clock.measure { graph = try AirwayGraph.load(from: index) }
        print("✓ Red de aerovías: \(format(graph.nodes.count)) puntos, \(format(graph.edgeCount)) tramos con sentido, en \(seconds(graphTime.inSeconds))")

        let planner = RoutePlanner(index: index, graph: graph, source: source)
        let request = RouteRequest(
            origin: positional[1], destination: positional[2],
            departureRunway: option("--pista-salida", in: args),
            arrivalRunway: option("--pista-llegada", in: args),
            cruiseFL: option("--nivel", in: args).flatMap(Int.init) ?? 350,
            alternatives: option("--alternativas", in: args).flatMap(Int.init) ?? 3,
            via: (option("--por", in: args) ?? "").split(separator: ",").map(String.init)
        )
        var options: [RouteOption] = []
        let t = try clock.measure { options = try planner.routes(request) }
        print("✓ \(options.count) rutas de \(request.origin.uppercased()) a \(request.destination.uppercased()) a FL\(request.cruiseFL) en \(String(format: "%.0f ms", t.inSeconds * 1000))")
        for (i, o) in options.enumerated() {
            print("\n  \(i + 1). \(o.routeString)")
            var detail = "     \(Int(o.distanceNm.rounded())) NM"
            if let sid = o.sid { detail += " · salida \(sid.ident)\(sid.runways.isEmpty ? "" : " (pista \(sid.runways.joined(separator: "/")))")" }
            if let star = o.star { detail += " · llegada \(star.ident)" }
            detail += o.airwayChanges == 1 ? " · 1 cambio de aerovía" : " · \(o.airwayChanges) cambios de aerovía"
            print(detail)
        }
        if let best = options.first {
            func lista(_ pts: [RouteWaypoint]) -> String {
                pts.map { $0.ident + ($0.restriction.map { " (\($0.text))" } ?? "") }.joined(separator: " → ")
            }
            if !best.departurePoints.isEmpty { print("\n  Salida punto por punto: \(lista(best.departurePoints))") }
            if !best.arrivalPoints.isEmpty { print("  Llegada punto por punto: \(lista(best.arrivalPoints))") }
            let avion = AircraftProfile.named(option("--avion", in: args) ?? "B738") ?? .boeing738
            let o = try index.airport(best.origin.ident), d = try index.airport(best.destination.ident)
            let alt = try AlternatePicker.pick(for: best.destination.ident, excluding: [best.origin.ident],
                                               minRunwayM: avion.minRunwayM, in: index)
            var input = FlightPlanInput(
                aircraft: avion, route: best,
                originElevationFt: o?.elevationFt ?? 0, destinationElevationFt: d?.elevationFt ?? 0,
                cruiseFt: option("--nivel", in: args).flatMap(Int.init).map { $0 * 100 },
                payloadKg: option("--carga", in: args).flatMap(Double.init), alternate: alt)
            if let grid = try? MoraParser.parse(contentsOf: source.moraFile) {
                input.minimumSafe = grid.profile(along: best.fullPath.map(\.coordinate))
                    .map { TerrainSample(distanceNm: $0.distanceNm, minimumSafeFt: $0.feet) }
                if let max = input.minimumSafe.max(by: { $0.minimumSafeFt < $1.minimumSafeFt }) {
                    print("\n✓ MORA (\(format(grid.count)) cuadros): máxima en la ruta \(FlightPlanCalculator.thousands(max.minimumSafeFt)) ft a \(Int(max.distanceNm)) NM de la salida")
                }
            } else {
                print("\n⚠︎ No pude leer earth_mora.dat")
            }
            if args.contains("--viento") {
                let alt0 = FlightPlanCalculator.calculate(input).geometry.cruiseFt
                let puntos = WindComponent.samplePoints(path: best.waypoints)
                do {
                    let w = try await WindsAloftClient().winds(at: puntos.map { ($0.latitude, $0.longitude) }, altitudeFt: alt0)
                    let vectors = w.map { WindVector(coordinate: Coordinate(latitude: $0.latitude, longitude: $0.longitude), directionDeg: $0.directionDeg, speedKt: $0.speedKt) }
                    input.windComponentKt = WindComponent.along(path: best.waypoints, winds: vectors)
                    let lista = w.map { String(format: "%03.0f°/%.0f kt", $0.directionDeg, $0.speedKt) }.joined(separator: ", ")
                    print("\n✓ Viento a \(w.first?.pressureHpa ?? 0) hPa en \(w.count) puntos: \(lista) → \(Int(input.windComponentKt.rounded())) kt (positivo de cola)")
                } catch {
                    print("\n⚠︎ Sin viento en altura: \(error)")
                }
            }
            let plan = FlightPlanCalculator.calculate(input)
            let g = plan.geometry
            print("\n✓ Plan con \(avion.name), ruta 1:")
            print("  Nivel FL\(plan.cruiseFL) (sugerido FL\(plan.suggestedCruiseFt / 100)), rumbo \(Int(plan.trueCourse.rounded()))°")
            print("  Ascenso \(Int(g.climbNm)) NM / \(Int(g.climbMinutes)) min · crucero \(Int(g.cruiseNm)) NM / \(Int(g.cruiseMinutes)) min · descenso \(Int(g.descentNm)) NM / \(Int(g.descentMinutes)) min")
            print("  Tiempo de vuelo \(Int(plan.flightMinutes / 60)) h \(Int(plan.flightMinutes.truncatingRemainder(dividingBy: 60))) min")
            if let alt { print("  Alternativo \(alt.ident) (\(alt.name)), a \(Int(alt.distanceNm)) NM") }
            if let procs = try? CIFPParser.parse(Data(contentsOf: source.cifpFile(icao: best.destination.ident)), icao: best.destination.ident) {
                let pista = ProcedureChoice.arrivalRunway(in: procs, starRunways: best.star?.runways ?? [])
                let app = ProcedureChoice.bestApproach(in: procs, runway: pista)
                print("  Llegada a la pista \(pista ?? "?") con \(app.map { "\(ApproachKind(ident: $0.ident).name) (\($0.ident))" } ?? "aproximación visual")")
            }
            let f = plan.fuel
            print("  Combustible: rodaje \(FlightPlanCalculator.kg(f.taxiKg)), viaje \(FlightPlanCalculator.kg(f.tripKg)), contingencia \(FlightPlanCalculator.kg(f.contingencyKg)), alternativo \(FlightPlanCalculator.kg(f.alternateKg)), reserva \(FlightPlanCalculator.kg(f.finalReserveKg)) → total \(FlightPlanCalculator.kg(f.blockKg))")
            let w = plan.weights
            print("  Pesos: sin combustible \(FlightPlanCalculator.kg(w.zeroFuelKg)), despegue \(FlightPlanCalculator.kg(w.takeoffKg)), aterrizaje \(FlightPlanCalculator.kg(w.landingKg))")
            for aviso in plan.warnings { print("  ⚠︎ \(aviso)") }
            if let destino = option("--fms", in: args) {
                let procs = try? CIFPParser.parse(Data(contentsOf: source.cifpFile(icao: best.destination.ident)), icao: best.destination.ident)
                let pista = procs.flatMap { ProcedureChoice.arrivalRunway(in: $0, starRunways: best.star?.runways ?? []) }
                let app = procs.flatMap { ProcedureChoice.bestApproach(in: $0, runway: pista) }
                let file = FMSFile.make(route: best, cycle: index.info.cycle ?? "0000",
                                        departureRunway: option("--pista-salida", in: args), arrivalRunway: pista,
                                        approach: app?.ident,
                                        approachTransition: app.flatMap { ProcedureChoice.approachTransition(of: $0, arrivalFixes: best.arrivalPoints.map(\.ident)) },
                                        originElevationFt: o?.elevationFt ?? 0,
                                        destinationElevationFt: d?.elevationFt ?? 0) { wp in
                    switch (try? index.waypoint(ident: wp.ident, region: wp.region))?.kind {
                    case .ndb: return 2
                    case .vor, .dme: return 3
                    default: return 11
                    }
                }
                let url = URL(fileURLWithPath: (destino as NSString).expandingTildeInPath)
                try file.text.write(to: url, atomically: true, encoding: .utf8)
                let again = try FMSFile.parse(String(contentsOf: url, encoding: .utf8))
                print("\n✓ .fms guardado en \(url.path) (\(file.waypoints.count) puntos, se relee \(again.text == file.text ? "igual" : "DISTINTO"))")
                print(file.text)
            }
        }
        print("\nPrueba de rutas: OK")
        return 0
    } catch {
        print("✗ \(error)")
        return 1
    }
}

func runXPlane(_ args: [String]) async -> Int32 {
    let port = option("--puerto", in: args).flatMap(Int.init) ?? XPlaneWebAPI.defaultPort
    let api = XPlaneWebAPI(port: port)
    print("Conectando con X-Plane en localhost:\(port)\n")
    do {
        let caps = try await api.capabilities()
        print("✓ X-Plane \(caps.xplaneVersion ?? "12.1.1 a 12.1.3") con API \(caps.apiVersions.joined(separator: ", "))")
        print(caps.canStartFlights
              ? "✓ Se pueden iniciar vuelos desde la app (API v3)"
              : "⚠︎ Para iniciar vuelos desde la app hace falta X-Plane 12.4 o más nuevo")
        guard let version = caps.bestVersion else {
            print("✗ No reconozco ninguna versión de la API")
            return 1
        }
        let (position, _) = try await api.aircraftPosition(version: version)
        print(String(format: "✓ Avión en %.5f, %.5f a %.0f ft, rumbo %.0f°, %.0f nudos",
                     position.latitude, position.longitude, position.altitudeFt, position.headingTrue, position.groundSpeedKt))
        print("\nPrueba de conexión: OK")
        return 0
    } catch {
        print("✗ \(error)")
        return 1
    }
}

let arguments = Array(CommandLine.arguments.dropFirst())
let status: Int32
switch arguments.first {
case "datos": status = runNavData(Array(arguments.dropFirst()))
case "xplane": status = await runXPlane(Array(arguments.dropFirst()))
case "aeropuertos": status = runAirports(Array(arguments.dropFirst()))
case "indice": status = runIndex(Array(arguments.dropFirst()))
case "ruta": status = await runRoute(Array(arguments.dropFirst()))
case "clima": status = await runWeather(Array(arguments.dropFirst()))
default:
    print(usage)
    status = 2
}
exit(status)
