import AppKit
import Foundation
import MapKit
import NavData
import NavIndex
import Observation
import PlanEngine
import RouteEngine
import SwiftUI
import Weather

/// Armado de rutas sin IA: origen, destino, nivel y pistas, y las alternativas que da el motor.
@MainActor
@Observable
final class RutaModel {
    enum Estado: Equatable {
        case inactivo
        case calculando(String)
        case listo
        case error(String)
    }

    var origen = "SABE"
    var destino = "SACO"
    /// Nivel de crucero en cientos de pies (350 = FL350), si lo elige el usuario.
    var nivelManual: Int?
    var pistaSalida: String?
    var pistaLlegada: String?
    var avion: AircraftProfile = AircraftProfile.named(UserDefaults.standard.string(forKey: "avion") ?? "") ?? .boeing738 {
        didSet {
            UserDefaults.standard.set(avion.id, forKey: "avion")
            if avion.id != oldValue.id { cargaKg = nil }
        }
    }
    /// Pasajeros y carga; `nil` usa la típica del avión.
    var cargaKg: Double?

    // Datos de los aeropuertos de la última búsqueda, para el plan.
    private(set) var elevacionOrigen = 0
    private(set) var elevacionDestino = 0
    private(set) var alternativo: AlternateAirport?
    private(set) var procedimientosDestino: AirportProcedures?
    private(set) var metarOrigen: Metar?
    private(set) var metarDestino: Metar?
    /// Pistas elegidas por viento (si había viento como para elegir).
    private(set) var vientoSalida: RunwayWind?
    private(set) var vientoLlegada: RunwayWind?
    private(set) var climaNoDisponible = false
    private let clima = WeatherClient()
    private let vientos = WindsAloftClient()
    /// Viento en altura sobre la ruta (Open-Meteo) y el nivel de presión usado.
    private(set) var vientosAltura: [WindVector] = []
    private(set) var nivelVientosHpa: Int?
    /// Último .fms guardado para la ruta elegida, o el error al guardar.
    private(set) var fmsGuardado: URL?
    private(set) var fmsError: String?

    private(set) var estado: Estado = .inactivo
    private(set) var opciones: [RouteOption] = []
    var elegida = 0
    private(set) var pistasOrigen: [String] = []
    private(set) var pistasDestino: [String] = []
    /// Sube cada vez que otra parte de la app pide mostrar el panel de ruta.
    private(set) var pedidosDePanel = 0

    private var planificador: RoutePlanner?
    private var planificadorDe: ObjectIdentifier?
    private var pruebaHecha = false

    var rutaElegida: RouteOption? { opciones.indices.contains(elegida) ? opciones[elegida] : nil }

    /// Nivel para buscar rutas: el elegido, o uno típico del avión (decide aerovías altas o bajas).
    var nivelParaRuta: Int { nivelManual ?? (avion.category == .jet ? 350 : 80) }

    var cargaEfectivaKg: Double { cargaKg ?? avion.typicalPayloadKg }
    var cargaMaximaKg: Double { avion.maxZeroFuelKg - avion.operatingEmptyKg }

    /// El plan de la ruta elegida. Es un cálculo de microsegundos: se rehace con cada cambio.
    var plan: FlightPlanResult? {
        guard let r = rutaElegida else { return nil }
        return FlightPlanCalculator.calculate(FlightPlanInput(
            aircraft: avion, route: r,
            originElevationFt: elevacionOrigen, destinationElevationFt: elevacionDestino,
            cruiseFt: nivelManual.map { $0 * 100 }, payloadKg: cargaKg, alternate: alternativo,
            windComponentKt: WindComponent.along(path: r.waypoints, winds: vientosAltura)
        ))
    }

    /// Pista de llegada y aproximación para la ruta elegida.
    var llegada: (pista: String?, aproximacion: Procedure?) {
        guard let procs = procedimientosDestino else { return (pistaLlegada, nil) }
        let pista = pistaLlegada ?? vientoLlegada?.runway
            ?? ProcedureChoice.arrivalRunway(in: procs, starRunways: rutaElegida?.star?.runways ?? [])
        return (pista, ProcedureChoice.bestApproach(in: procs, runway: pista))
    }

    var calculando: Bool {
        if case .calculando = estado { return true }
        return false
    }

    // MARK: Acciones

    func invertir() {
        swap(&origen, &destino)
        swap(&pistaSalida, &pistaLlegada)
        swap(&pistasOrigen, &pistasDestino)
    }

    func salirDe(_ codigo: String) {
        if origen != codigo { pistaSalida = nil; pistasOrigen = [] }
        origen = codigo
        pedidosDePanel += 1
    }

    func llegarA(_ codigo: String) {
        if destino != codigo { pistaLlegada = nil; pistasDestino = [] }
        destino = codigo
        pedidosDePanel += 1
    }

    func elegir(_ i: Int, nav: NavegacionModel) {
        if i != elegida { fmsGuardado = nil; fmsError = nil }
        elegida = i
        if let r = rutaElegida { nav.camara = .region(Self.region(de: r)) }
    }

    /// Guarda la ruta elegida como .fms en `Output/FMS plans/` de X-Plane, para cargarla en el FMC.
    func guardarFMS(nav: NavegacionModel, carpeta: URL?) {
        fmsGuardado = nil
        fmsError = nil
        guard let r = rutaElegida, let indice = nav.indice, let carpeta else {
            fmsError = "Falta la ruta o la carpeta de X-Plane."
            return
        }
        let file = FMSFile.make(
            route: r, cycle: indice.info.cycle ?? "0000",
            departureRunway: pistaSalida ?? vientoSalida?.runway,
            arrivalRunway: llegada.pista, approach: llegada.aproximacion?.ident,
            originElevationFt: elevacionOrigen, destinationElevationFt: elevacionDestino
        ) { wp in
            switch (try? indice.waypoint(ident: wp.ident, region: wp.region))?.kind {
            case .ndb: return 2
            case .vor, .dme: return 3
            default: return 11
            }
        }
        do {
            let folder = carpeta.appendingPathComponent("Output/FMS plans", isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(file.name + ".fms")
            try file.text.write(to: url, atomically: true, encoding: .utf8)
            // Comprobación: se relee y tiene que dar lo mismo.
            guard try FMSFile.parse(String(contentsOf: url, encoding: .utf8)) == file else {
                fmsError = "El archivo se guardó pero al releerlo no coincide."
                return
            }
            fmsGuardado = url
        } catch {
            fmsError = "No pude guardar el plan: \(error.localizedDescription)"
        }
    }

    func copiarRutaElegida() {
        guard let r = rutaElegida else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(r.routeString, forType: .string)
    }

    /// Busca rutas en segundo plano. La primera vez arma la red de aerovías (menos de un segundo).
    func calcular(nav: NavegacionModel, carpeta: URL?) {
        guard let indice = nav.indice, let carpeta else {
            estado = .error("Primero elegí la carpeta de X-Plane en la pestaña Pruebas.")
            return
        }
        let id = ObjectIdentifier(indice)
        let existente = planificadorDe == id ? planificador : nil
        estado = .calculando(existente == nil ? "Armando la red de aerovías…" : "Buscando rutas…")
        let textoOrigen = origen, textoDestino = destino
        let nivel = nivelParaRuta, ps = pistaSalida, pl = pistaLlegada
        let pistaMinima = avion.minRunwayM

        let maxCruzado = avion.maxCrosswindKt
        let clima = clima
        let vientos = vientos
        let avionElegido = avion
        let nivelElegido = nivelManual

        Task {
            do {
                let r = try await Task.detached(priority: .userInitiated) { () async throws -> Resultado in
                    let source = try NavDataLocator.locate(xplaneRoot: carpeta)
                    let plan = try existente ?? RoutePlanner(
                        index: indice,
                        graph: AirwayGraph.load(from: indice),
                        source: source
                    )
                    let o = try Self.resolver(textoOrigen, en: indice)
                    let d = try Self.resolver(textoDestino, en: indice)
                    let aptO = try? indice.airport(o), aptD = try? indice.airport(d)
                    let procsO = Self.procedimientos(o, source)
                    let procsD = Self.procedimientos(d, source)

                    // Clima: si hay viento, la pista se elige por viento de frente.
                    let metars = try? await clima.metars(for: [o, d])
                    let mO = metars?[o], mD = metars?[d]
                    var vientoO: RunwayWind?, vientoD: RunwayWind?
                    if ps == nil, let m = mO, let apt = aptO {
                        let conSalida = (procsO?.sids ?? []).flatMap { $0.transitions.filter { $0.hasPrefix("RW") } }.map { String($0.dropFirst(2)) }
                        vientoO = RunwaySelector.best(runways: apt.runways, windDirection: m.windDirection, windSpeedKt: m.windSpeedKt,
                                                      gustKt: m.gustKt, maxCrosswindKt: maxCruzado, minLengthM: pistaMinima, among: conSalida)
                    }
                    if pl == nil, let m = mD, let apt = aptD {
                        let conAproximacion = (procsD?.approaches ?? []).compactMap { ProcedureChoice.runway(ofApproach: $0.ident) }
                        vientoD = RunwaySelector.best(runways: apt.runways, windDirection: m.windDirection, windSpeedKt: m.windSpeedKt,
                                                      gustKt: m.gustKt, maxCrosswindKt: maxCruzado, minLengthM: pistaMinima, among: conAproximacion)
                    }

                    let opciones = try plan.routes(RouteRequest(
                        origin: o, destination: d,
                        departureRunway: ps ?? vientoO?.runway, arrivalRunway: pl ?? vientoD?.runway,
                        cruiseFL: nivel, alternatives: 3
                    ))
                    let alternativo = try? AlternatePicker.pick(for: d, excluding: [o], minRunwayM: pistaMinima, in: indice)

                    // Viento en altura al nivel de crucero, sobre los puntos de todas las alternativas.
                    var vientosRuta: [WindVector] = []
                    var hPa: Int?
                    if let primera = opciones.first {
                        let sinViento = FlightPlanCalculator.calculate(FlightPlanInput(
                            aircraft: avionElegido, route: primera,
                            originElevationFt: aptO?.elevationFt ?? 0, destinationElevationFt: aptD?.elevationFt ?? 0,
                            cruiseFt: nivelElegido.map { $0 * 100 }))
                        var puntos: [Coordinate] = []
                        for op in opciones {
                            for p in WindComponent.samplePoints(path: op.waypoints, max: 4)
                            where !puntos.contains(where: { Geo.distanceNm($0, p) < 60 }) {
                                puntos.append(p)
                            }
                        }
                        let altura = sinViento.geometry.cruiseFt
                        if let w = try? await vientos.winds(at: puntos.prefix(10).map { ($0.latitude, $0.longitude) }, altitudeFt: altura) {
                            vientosRuta = w.map { WindVector(coordinate: Coordinate(latitude: $0.latitude, longitude: $0.longitude),
                                                             directionDeg: $0.directionDeg, speedKt: $0.speedKt) }
                            hPa = w.first?.pressureHpa
                        }
                    }
                    return Resultado(
                        planificador: plan, origen: o, destino: d, opciones: opciones,
                        pistasOrigen: Self.pistas(de: o, en: indice),
                        pistasDestino: Self.pistas(de: d, en: indice),
                        elevacionOrigen: aptO?.elevationFt ?? 0,
                        elevacionDestino: aptD?.elevationFt ?? 0,
                        alternativo: alternativo,
                        procedimientosDestino: procsD,
                        metarOrigen: mO, metarDestino: mD,
                        vientoSalida: vientoO, vientoLlegada: vientoD,
                        climaNoDisponible: metars == nil,
                        vientosAltura: vientosRuta, nivelVientosHpa: hPa
                    )
                }.value
                planificador = r.planificador
                planificadorDe = id
                origen = r.origen
                destino = r.destino
                pistasOrigen = r.pistasOrigen
                pistasDestino = r.pistasDestino
                elevacionOrigen = r.elevacionOrigen
                elevacionDestino = r.elevacionDestino
                alternativo = r.alternativo
                procedimientosDestino = r.procedimientosDestino
                metarOrigen = r.metarOrigen
                metarDestino = r.metarDestino
                vientoSalida = r.vientoSalida
                vientoLlegada = r.vientoLlegada
                climaNoDisponible = r.climaNoDisponible
                vientosAltura = r.vientosAltura
                nivelVientosHpa = r.nivelVientosHpa
                opciones = r.opciones
                elegida = 0
                estado = .listo
                if let primera = r.opciones.first {
                    withAnimation(.easeInOut(duration: 0.6)) { nav.camara = .region(Self.region(de: primera)) }
                }
            } catch {
                opciones = []
                estado = .error(String(describing: error))
            }
        }
    }

    /// Para capturas automáticas: `open --env COPILOTO_RUTA="SABE SACO" Copiloto.app`.
    func calcularSiLoPideLaPrueba(nav: NavegacionModel, carpeta: URL?) {
        guard !pruebaHecha, nav.indice != nil,
              let texto = ProcessInfo.processInfo.environment["COPILOTO_RUTA"] else { return }
        let partes = texto.split(separator: " ").map(String.init)
        guard partes.count >= 2 else { return }
        pruebaHecha = true
        origen = partes[0]
        destino = partes[1]
        if partes.count >= 3, let fl = Int(partes[2]) { nivelManual = fl }
        pedidosDePanel += 1
        calcular(nav: nav, carpeta: carpeta)
    }

    // MARK: Ayudas

    private struct Resultado: Sendable {
        var planificador: RoutePlanner
        var origen: String
        var destino: String
        var opciones: [RouteOption]
        var pistasOrigen: [String]
        var pistasDestino: [String]
        var elevacionOrigen: Int
        var elevacionDestino: Int
        var alternativo: AlternateAirport?
        var procedimientosDestino: AirportProcedures?
        var metarOrigen: Metar?
        var metarDestino: Metar?
        var vientoSalida: RunwayWind?
        var vientoLlegada: RunwayWind?
        var climaNoDisponible: Bool
        var vientosAltura: [WindVector]
        var nivelVientosHpa: Int?
    }

    nonisolated static func procedimientos(_ icao: String, _ source: NavDataSource) -> AirportProcedures? {
        guard let data = try? Data(contentsOf: source.cifpFile(icao: icao), options: .mappedIfSafe) else { return nil }
        return CIFPParser.parse(data, icao: icao)
    }

    /// Acepta el código OACI ("SACO"), el IATA ("COR") o el nombre ("córdoba").
    nonisolated static func resolver(_ texto: String, en indice: NavIndex) throws -> String {
        let limpio = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        if limpio.count == 4, (try? indice.airport(limpio.uppercased())) != nil {
            return limpio.uppercased()
        }
        if let punto = try indice.search(limpio, limit: 20).first(where: { $0.kind == .airport }) {
            return punto.ident
        }
        throw RouteError.unknownAirport(limpio)
    }

    nonisolated static func pistas(de codigo: String, en indice: NavIndex) -> [String] {
        guard let apt = try? indice.airport(codigo) else { return [] }
        return apt.runways.filter { !$0.isWater }.flatMap { $0.ends.map(\.ident) }.sorted()
    }

    static func region(de r: RouteOption) -> MKCoordinateRegion {
        let lats = r.waypoints.map(\.coordinate.latitude)
        let lons = r.waypoints.map(\.coordinate.longitude)
        let minLat = lats.min() ?? 0, maxLat = lats.max() ?? 0
        let minLon = lons.min() ?? 0, maxLon = lons.max() ?? 0
        return MKCoordinateRegion(
            center: .init(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2),
            span: .init(latitudeDelta: max(0.5, (maxLat - minLat) * 1.35), longitudeDelta: max(0.5, (maxLon - minLon) * 1.35))
        )
    }

    /// Explicación para principiantes de cada parte de la ruta elegida.
    static func explicacion(de r: RouteOption) -> [(titulo: String, texto: String)] {
        var partes: [(String, String)] = []
        if let sid = r.sid {
            let pistas = sid.runways.isEmpty ? "" : " desde la pista \(sid.runways.joined(separator: " o "))"
            partes.append((sid.ident, "Salida publicada (SID)\(pistas): el camino fijo que se vuela al despegar. Termina en \(sid.fix.ident)."))
        } else {
            partes.append((r.start.ident, "El aeropuerto no tiene salidas publicadas: se va directo a \(r.start.ident), el punto de aerovía más cercano."))
        }
        var anterior = r.start.ident
        var i = 0
        while i < r.steps.count {
            let aerovia = r.steps[i].airway
            var j = i
            while j + 1 < r.steps.count, r.steps[j + 1].airway == aerovia, aerovia != nil { j += 1 }
            let hasta = r.steps[j].to.ident
            let puntos = j - i + 1
            if let aerovia {
                let tipo = aerovia.hasPrefix("U") ? "alta" : "baja"
                partes.append((aerovia, "Aerovía \(tipo): una ruta en el cielo entre puntos. De \(anterior) a \(hasta)\(puntos > 1 ? ", pasando por \(puntos - 1) puntos" : "")."))
            } else {
                partes.append(("DCT", "Directo de \(anterior) a \(hasta), sin aerovía."))
            }
            anterior = hasta
            i = j + 1
        }
        if let star = r.star {
            partes.append((star.ident, "Llegada publicada (STAR): baja ordenadamente desde \(star.fix.ident) hasta la aproximación."))
        } else {
            partes.append((r.destination.ident, "El aeropuerto no tiene llegadas publicadas: desde \(anterior) se va directo a la aproximación."))
        }
        return partes
    }
}
