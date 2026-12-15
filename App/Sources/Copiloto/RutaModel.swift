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
import XPlaneBridge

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
    /// Puntos por los que pasar, en orden: aeródromos (VIC), VOR o puntos. Pueden ser muchos
    /// (puntos de control, navegación a la estima).
    var puntosVia: [String] = []
    /// Cómo se arma: automática por aerovías (con salida y llegada publicadas) o manual, directo de punto a punto.
    /// Mientras está prendido, tocar el mapa suma puntos al recorrido.
    var marcandoEnMapa = false
    var manual = UserDefaults.standard.bool(forKey: "rutaManual") {
        didSet { UserDefaults.standard.set(manual, forKey: "rutaManual") }
    }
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
    /// Altitud de transición publicada en los procedimientos (en Argentina, 3.000 ft).
    private(set) var altitudTransicion: Int?
    private(set) var metarOrigen: Metar?
    private(set) var metarDestino: Metar?
    /// Pronósticos del destino y del alternativo (aeródromos chicos no tienen).
    private(set) var tafDestino: Taf?
    private(set) var tafAlternativo: Taf?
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

    enum EstadoVuelo: Equatable {
        case inactivo
        case iniciando(String)
        case listo(String)
        case error(String)
    }
    private(set) var vuelo: EstadoVuelo = .inactivo

    private(set) var estado: Estado = .inactivo
    private(set) var opciones: [RouteOption] = []
    var elegida = 0
    private(set) var pistasOrigen: [String] = []
    private(set) var pistasDestino: [String] = []
    /// Sube cada vez que otra parte de la app pide mostrar el panel de ruta.
    private(set) var pedidosDePanel = 0

    private var planificador: RoutePlanner?
    private var planificadorDe: ObjectIdentifier?
    /// Altura mínima segura por cuadro de 1° (de `earth_mora.dat`); se lee una vez.
    private var mora: MoraGrid?
    private var pruebaHecha = false

    var rutaElegida: RouteOption? { opciones.indices.contains(elegida) ? opciones[elegida] : nil }

    /// Nivel para buscar rutas: el elegido, o uno típico del avión (decide aerovías altas o bajas).
    /// Nombre del aeropuerto para mostrar debajo del código ("Aeroparque Jorge Newbery").
    func nombreAeropuerto(_ texto: String, indice: NavIndex?) -> String? {
        let codigo = texto.trimmingCharacters(in: .whitespaces).uppercased()
        guard codigo.count >= 3, codigo.count <= 7, let indice else { return nil }
        if let guardado = nombres[codigo] { return guardado }
        let apt = (try? indice.airport(codigo))
            ?? (try? indice.search(codigo, limit: 5).first { $0.kind == .airport && $0.altIdent == codigo }).flatMap { try? indice.airport($0.ident) }
        let nombre = apt.map { $0.name == $0.name.uppercased() ? $0.name.capitalized : $0.name }
        nombres[codigo] = nombre
        return nombre
    }
    @ObservationIgnored private var nombres: [String: String?] = [:]

    /// Qué es un punto intermedio: "Aeródromo · Victoria", "VOR · Rosario", "Punto".
    func descripcionPunto(_ codigo: String, indice: NavIndex?) -> String? {
        let clave = codigo + "|" + origen
        if let guardado = descripciones[clave] { return guardado }
        if let propio = UserWaypoint.parse(codigo) {
            func gms(_ v: Double, _ pos: String, _ neg: String) -> String {
                let total = Int((abs(v) * 60).rounded())
                return "\(total / 60)°\(String(format: "%02d", total % 60))'\(v < 0 ? neg : pos)"
            }
            return "Punto propio · \(gms(propio.coordinate.latitude, "N", "S")) \(gms(propio.coordinate.longitude, "E", "O"))"
        }
        guard let indice else { return nil }
        // Hay códigos repetidos en el mundo (RAF es Rafaela y también un VOR en Arabia): se elige el más
        // cercano al origen, igual que hace el planificador con los puntos intermedios.
        let ref = (try? Self.resolver(origen, en: indice)).flatMap { o in
            (try? indice.search(o, limit: 5))?.first { $0.kind == .airport && $0.ident == o }?.coordinate
        }
        let p = (try? indice.search(codigo, near: ref, limit: 50))?
            .filter { $0.ident == codigo || $0.altIdent == codigo }
            .min { a, b in
                guard let ref else { return false }
                return Geo.distanceNm(a.coordinate, ref) < Geo.distanceNm(b.coordinate, ref)
            }
        let texto = p.map { p -> String in
            let nombre = p.kind == .airport ? (nombreAeropuerto(codigo, indice: indice) ?? p.name) : p.name.capitalized
            return nombre.isEmpty || nombre == p.ident ? p.kind.nombre : "\(p.kind.nombre) · \(nombre)"
        }
        descripciones[clave] = texto
        return texto
    }
    @ObservationIgnored private var descripciones: [String: String?] = [:]

    var nivelParaRuta: Int { nivelManual ?? (avion.category == .jet ? 350 : 80) }

    var cargaEfectivaKg: Double { cargaKg ?? avion.typicalPayloadKg }
    var cargaMaximaKg: Double { avion.maxZeroFuelKg - avion.operatingEmptyKg }

    /// El plan de la ruta elegida. Se recalcula solo cuando cambia algo que lo afecta:
    /// las vistas lo piden muchas veces por segundo (con X-Plane conectado, cada segundo).
    var plan: FlightPlanResult? {
        guard let r = rutaElegida else { return nil }
        var h = Hasher()
        h.combine(r.id)
        h.combine(avion)
        h.combine(elevacionOrigen)
        h.combine(elevacionDestino)
        h.combine(nivelManual)
        h.combine(cargaKg)
        h.combine(alternativo)
        h.combine(vientosAltura)
        h.combine(mora == nil)
        let clave = h.finalize()
        if let guardado = planGuardado, guardado.clave == clave { return guardado.plan }
        let nuevo = FlightPlanCalculator.calculate(FlightPlanInput(
            aircraft: avion, route: r,
            originElevationFt: elevacionOrigen, destinationElevationFt: elevacionDestino,
            cruiseFt: nivelManual.map { $0 * 100 }, payloadKg: cargaKg, alternate: alternativo,
            windComponentKt: WindComponent.along(path: r.waypoints, winds: vientosAltura),
            minimumSafe: mora.map { grid in
                grid.profile(along: r.fullPath.map(\.coordinate)).map { TerrainSample(distanceNm: $0.distanceNm, minimumSafeFt: $0.feet) }
            } ?? []
        ))
        planGuardado = (clave, nuevo)
        return nuevo
    }
    @ObservationIgnored private var planGuardado: (clave: Int, plan: FlightPlanResult)?

    /// Pista de llegada y aproximación para la ruta elegida.
    var llegada: (pista: String?, aproximacion: Procedure?) {
        guard let procs = procedimientosDestino else { return (pistaLlegada, nil) }
        let pista = pistaLlegada ?? vientoLlegada?.runway
            ?? ProcedureChoice.arrivalRunway(in: procs, starRunways: rutaElegida?.star?.runways ?? [])
        return (pista, ProcedureChoice.bestApproach(in: procs, runway: pista))
    }

    /// Pista de salida: la elegida, la del viento o la primera de la salida publicada.
    var pistaDeSalida: String? { pistaSalida ?? vientoSalida?.runway ?? rutaElegida?.sid?.runways.first }

    /// La guía de cabina con los valores del plan elegido.
    func guia(peso: @escaping @Sendable (Double) -> String) -> [GuideSection] {
        guard let plan, let r = rutaElegida else { return [] }
        let l = llegada
        let app = l.aproximacion.map { "\(ApproachKind(ident: $0.ident).name) \($0.ident)" }
        return CockpitGuide.sections(GuideInput(
            plan: plan, route: r, fmsName: "\(r.origin.ident)\(r.destination.ident)",
            departureRunway: pistaDeSalida, arrivalRunway: l.pista, approach: app,
            transitionAltitudeFt: altitudTransicion,
            originQnhHpa: metarOrigen?.qnhHpa.map { Int($0.rounded()) },
            destinationQnhHpa: metarDestino?.qnhHpa.map { Int($0.rounded()) },
            approachIdent: l.aproximacion?.ident, approachTransition: transicionAproximacion,
            weight: peso
        ))
    }

    /// Transición de la aproximación que empalma con el final de la llegada ("IRETI").
    var transicionAproximacion: String? {
        guard let app = llegada.aproximacion, let r = rutaElegida else { return nil }
        return ProcedureChoice.approachTransition(of: app, arrivalFixes: r.arrivalPoints.map(\.ident))
    }

    /// Hora estimada de llegada si se sale ahora.
    var llegadaEstimada: Date? { plan.map { Date().addingTimeInterval($0.flightMinutes * 60) } }

    var calculando: Bool {
        if case .calculando = estado { return true }
        return false
    }

    // MARK: Acciones

    func invertir() {
        swap(&origen, &destino)
        swap(&pistaSalida, &pistaLlegada)
        swap(&pistasOrigen, &pistasDestino)
        puntosVia.reverse()
    }

    func salirDe(_ codigo: String) {
        if origen != codigo { pistaSalida = nil; pistasOrigen = [] }
        origen = codigo
        pedidosDePanel += 1
    }

    func pasarPor(_ codigo: String) {
        agregarPunto(codigo)
    }

    /// Agrega un punto al final de los intermedios (o en `posicion`). Se puede repetir un punto si no queda pegado al mismo.
    func agregarPunto(_ codigo: String, en posicion: Int? = nil) {
        let c = codigo.trimmingCharacters(in: .whitespaces).uppercased()
        guard !c.isEmpty else { return }
        let i = min(max(0, posicion ?? puntosVia.count), puntosVia.count)
        if i > 0, puntosVia[i - 1] == c { return }
        if i < puntosVia.count, puntosVia[i] == c { return }
        puntosVia.insert(c, at: i)
    }

    func quitarPunto(en i: Int) {
        guard puntosVia.indices.contains(i) else { return }
        puntosVia.remove(at: i)
    }

    func moverPuntos(desde: IndexSet, hasta: Int) {
        puntosVia.move(fromOffsets: desde, toOffset: hasta)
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
            arrivalRunway: llegada.pista, approach: llegada.aproximacion?.ident, approachTransition: transicionAproximacion,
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
            guard try FMSFile.parse(String(contentsOf: url, encoding: .utf8)).text == file.text else {
                fmsError = "El archivo se guardó pero al releerlo no coincide."
                return
            }
            fmsGuardado = url
        } catch {
            fmsError = "No pude guardar el plan: \(error.localizedDescription)"
        }
    }

    /// Arranca el vuelo en X-Plane (12.4+): el avión del plan, en un puesto del aeropuerto de salida,
    /// con el combustible y la carga calculados. X-Plane tiene que estar abierto.
    func volarEnXPlane(nav: NavegacionModel, carpeta: URL?, climaReal: Bool, motores: Bool) async {
        guard let plan, let indice = nav.indice, let carpeta else {
            vuelo = .error("Primero buscá una ruta.")
            return
        }
        vuelo = .iniciando("Buscando X-Plane…")
        do {
            let caps = try await XPlaneWebAPI().capabilities()
            guard caps.canStartFlights else {
                vuelo = .error("Este X-Plane no deja iniciar vuelos desde otra app: hace falta la versión 12.4 o más nueva.")
                return
            }
        } catch {
            vuelo = .error("No encuentro X-Plane abierto. Abrilo, esperá a que cargue y tocá de nuevo.")
            return
        }
        let avion = plan.aircraft
        let acfURL = carpeta.appendingPathComponent(avion.xplanePath)
        let texto = (try? String(contentsOf: acfURL, encoding: .utf8)) ?? (try? String(contentsOf: acfURL, encoding: .isoLatin1))
        guard let acfText = texto else {
            vuelo = .error("No encuentro el avión en \(avion.xplanePath).")
            return
        }
        let acf = AircraftFile.parse(acfText)
        let aeropuerto = try? indice.airport(origen)
        let puesto = aeropuerto.flatMap { Self.puesto(en: $0, jet: avion.category == .jet) }
        let pista = pistaSalida ?? vientoSalida?.runway ?? rutaElegida?.sid?.runways.first ?? aeropuerto?.runways.first?.ends.first?.ident
        let inicio: FlightStart.Start
        if let puesto {
            inicio = .ramp(airport: origen, ramp: puesto)
        } else if let pista {
            inicio = .runway(airport: origen, runway: pista)
        } else {
            vuelo = .error("No encontré dónde poner el avión en \(origen).")
            return
        }
        let start = FlightStart(
            aircraftPath: avion.xplanePath, start: inicio,
            payloadKg: acf.payloadPerStation(totalKg: plan.weights.payloadKg, airliner: avion.category == .jet),
            fuelKg: acf.fuelPerTank(totalKg: plan.fuel.blockKg),
            enginesRunning: motores,
            weather: climaReal ? .real : .preset(Self.presetClima(metarOrigen))
        )
        let lugar = puesto.map { "puesto \($0)" } ?? "pista \(pista ?? "")"
        vuelo = .iniciando("Cargando el \(avion.nombreCorto) en \(origen), \(lugar)… (tarda hasta 30 segundos)")
        do {
            try await XPlaneWebAPI(transport: URLSessionTransport(timeout: 60)).startFlight(start)
            vuelo = .listo("Listo: \(avion.nombreCorto) en \(origen), \(lugar), con \(FlightPlanCalculator.kg(plan.fuel.blockKg)) de combustible.")
        } catch {
            vuelo = .error("X-Plane no pudo iniciar el vuelo: \(error)")
        }
    }

    /// Un puesto con nombre: para jets, una puerta (gate) que acepte jets; para avionetas, un lugar de estacionamiento.
    nonisolated static func puesto(en apt: Airport, jet: Bool) -> String? {
        let conNombre = apt.ramps.filter { !$0.name.isEmpty }
        if jet {
            return (conNombre.first { $0.type == "gate" && $0.acceptsJets } ?? conNombre.first { $0.acceptsJets })?.name
        }
        let props: (Ramp) -> Bool = { $0.aircraftTypes.contains("props") || $0.aircraftTypes.contains("all") }
        return (conNombre.first { $0.type == "tie_down" && props($0) } ?? conNombre.first(where: props) ?? conNombre.first)?.name
    }

    /// Clima de X-Plane parecido al METAR (sin lluvia: X-Plane 12.4.4 se cierra con lluvia en algunos aviones).
    nonisolated static func presetClima(_ metar: Metar?) -> String {
        switch metar?.flightCategory {
        case "MVFR": return "vfr_broken"
        case "IFR", "LIFR": return "marginal_vfr_overcast"
        default: return metar?.cover == "CAVOK" || metar?.cover == "CLR" ? "vfr_few_clouds" : "vfr_scattered"
        }
    }

    func copiarRutaElegida() {
        guard let r = rutaElegida else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(r.routeString, forType: .string)
    }

    /// Busca rutas en segundo plano. La primera vez arma la red de aerovías (menos de un segundo).
    /// Recalcula sola cuando cambian los puntos o el modo, sin mover el mapa. Espera un instante
    /// por si se agregan varios seguidos.
    func recalcularAlEditar(nav: NavegacionModel, carpeta: URL?) {
        tareaEdicion?.cancel()
        guard nav.indice != nil, carpeta != nil,
              !origen.trimmingCharacters(in: .whitespaces).isEmpty,
              !destino.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        tareaEdicion = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled, let self else { return }
            // Mismo origen y destino ya calculados: solo se rearma la ruta (rápido), se mantiene el clima.
            if let plan = self.planificador, let indice = nav.indice, self.planificadorDe == ObjectIdentifier(indice),
               !self.opciones.isEmpty,
               let o = try? Self.resolver(self.origen, en: indice), o == self.opciones[0].origin.ident,
               let d = try? Self.resolver(self.destino, en: indice), d == self.opciones[0].destination.ident {
                let pedido = RouteRequest(
                    origin: o, destination: d,
                    departureRunway: self.pistaSalida ?? self.vientoSalida?.runway,
                    arrivalRunway: self.pistaLlegada ?? self.vientoLlegada?.runway,
                    cruiseFL: self.nivelParaRuta, alternatives: 3, via: self.puntosVia, directOnly: self.manual)
                do {
                    let nuevas = try await Task.detached(priority: .userInitiated) { try plan.routes(pedido) }.value
                    guard !Task.isCancelled else { return }
                    self.opciones = nuevas
                    self.elegida = 0
                    self.fmsGuardado = nil
                    self.fmsError = nil
                    self.estado = .listo
                } catch {
                    guard !Task.isCancelled else { return }
                    self.opciones = []
                    self.estado = .error(String(describing: error))
                }
            } else {
                self.calcular(nav: nav, carpeta: carpeta, centrar: false)
            }
        }
    }
    @ObservationIgnored private var tareaEdicion: Task<Void, Never>?

    func calcular(nav: NavegacionModel, carpeta: URL?, centrar: Bool = true) {
        guard let indice = nav.indice, let carpeta else {
            estado = .error("Primero elegí la carpeta de X-Plane en la pestaña Pruebas.")
            return
        }
        let id = ObjectIdentifier(indice)
        let existente = planificadorDe == id ? planificador : nil
        estado = .calculando(existente == nil ? "Armando la red de aerovías…" : "Buscando rutas…")
        let textoOrigen = origen, textoDestino = destino, puntosVia = puntosVia, manual = manual
        let nivel = nivelParaRuta, ps = pistaSalida, pl = pistaLlegada
        let pistaMinima = avion.minRunwayM

        let maxCruzado = avion.maxCrosswindKt
        let clima = clima
        let vientos = vientos
        let avionElegido = avion
        let nivelElegido = nivelManual
        let moraCargada = mora

        Task {
            do {
                let r = try await Task.detached(priority: .userInitiated) { () async throws -> Resultado in
                    let source = try NavDataLocator.locate(xplaneRoot: carpeta)
                    let mora = moraCargada ?? (try? MoraParser.parse(contentsOf: source.moraFile))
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
                        cruiseFL: nivel, alternatives: 3, via: puntosVia, directOnly: manual
                    ))
                    let alternativo = try? AlternatePicker.pick(for: d, excluding: [o], minRunwayM: pistaMinima, in: indice)
                    // Pronósticos (TAF) del destino y del alternativo, si tienen.
                    let tafs = try? await clima.tafs(for: [d] + [alternativo?.ident].compactMap { $0 })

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
                        planificador: plan, mora: mora, origen: o, destino: d, opciones: opciones,
                        pistasOrigen: Self.pistas(de: o, en: indice),
                        pistasDestino: Self.pistas(de: d, en: indice),
                        elevacionOrigen: aptO?.elevationFt ?? 0,
                        elevacionDestino: aptD?.elevationFt ?? 0,
                        alternativo: alternativo,
                        procedimientosDestino: procsD,
                        altitudTransicion: procsO?.transitionAltitudeFt ?? procsD?.transitionAltitudeFt,
                        metarOrigen: mO, metarDestino: mD,
                        tafDestino: tafs?[d], tafAlternativo: alternativo.flatMap { tafs?[$0.ident] },
                        vientoSalida: vientoO, vientoLlegada: vientoD,
                        climaNoDisponible: metars == nil,
                        vientosAltura: vientosRuta, nivelVientosHpa: hPa
                    )
                }.value
                planificador = r.planificador
                mora = r.mora
                planificadorDe = id
                origen = r.origen
                destino = r.destino
                pistasOrigen = r.pistasOrigen
                pistasDestino = r.pistasDestino
                elevacionOrigen = r.elevacionOrigen
                elevacionDestino = r.elevacionDestino
                alternativo = r.alternativo
                procedimientosDestino = r.procedimientosDestino
                altitudTransicion = r.altitudTransicion
                metarOrigen = r.metarOrigen
                metarDestino = r.metarDestino
                tafDestino = r.tafDestino
                tafAlternativo = r.tafAlternativo
                vientoSalida = r.vientoSalida
                vientoLlegada = r.vientoLlegada
                climaNoDisponible = r.climaNoDisponible
                vientosAltura = r.vientosAltura
                nivelVientosHpa = r.nivelVientosHpa
                opciones = r.opciones
                elegida = 0
                estado = .listo
                fotoDelPerfilSiLaPideLaPrueba()
                if centrar, let primera = r.opciones.first {
                    withAnimation(.easeInOut(duration: 0.6)) { nav.camara = .region(Self.region(de: primera)) }
                }
            } catch {
                opciones = []
                estado = .error(String(describing: error))
            }
        }
    }

    /// Para revisar el gráfico sin permisos de pantalla: `--env COPILOTO_FOTO=/tmp/perfil.png` guarda el perfil como imagen.
    private func fotoDelPerfilSiLaPideLaPrueba() {
        guard let destino = ProcessInfo.processInfo.environment["COPILOTO_FOTO"], let plan else { return }
        let vista = PerfilView(plan: plan).frame(width: 760, height: 300).padding(8).background(Color.white)
        let render = ImageRenderer(content: vista)
        render.scale = 2
        guard let imagen = render.nsImage, let tiff = imagen.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: URL(fileURLWithPath: destino))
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
        var mora: MoraGrid?
        var origen: String
        var destino: String
        var opciones: [RouteOption]
        var pistasOrigen: [String]
        var pistasDestino: [String]
        var elevacionOrigen: Int
        var elevacionDestino: Int
        var alternativo: AlternateAirport?
        var procedimientosDestino: AirportProcedures?
        var altitudTransicion: Int?
        var metarOrigen: Metar?
        var metarDestino: Metar?
        var tafDestino: Taf?
        var tafAlternativo: Taf?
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
