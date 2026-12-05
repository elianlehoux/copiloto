import Foundation
import NavData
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
  xpcheck xplane [--puerto 8086]
      Se conecta a X-Plane abierto y muestra la versión y la posición del avión.
"""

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
default:
    print(usage)
    status = 2
}
exit(status)
