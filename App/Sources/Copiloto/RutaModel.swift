import AppKit
import Foundation
import MapKit
import NavData
import NavIndex
import Observation
import RouteEngine
import SwiftUI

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
    /// Nivel de crucero en cientos de pies (350 = FL350).
    var nivel = 350
    var pistaSalida: String?
    var pistaLlegada: String?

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
        elegida = i
        if let r = rutaElegida { nav.camara = .region(Self.region(de: r)) }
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
        let nivel = nivel, ps = pistaSalida, pl = pistaLlegada

        Task {
            do {
                let r = try await Task.detached(priority: .userInitiated) { () throws -> Resultado in
                    let plan = try existente ?? RoutePlanner(
                        index: indice,
                        graph: AirwayGraph.load(from: indice),
                        source: NavDataLocator.locate(xplaneRoot: carpeta)
                    )
                    let o = try Self.resolver(textoOrigen, en: indice)
                    let d = try Self.resolver(textoDestino, en: indice)
                    let opciones = try plan.routes(RouteRequest(
                        origin: o, destination: d,
                        departureRunway: ps, arrivalRunway: pl,
                        cruiseFL: nivel, alternatives: 3
                    ))
                    return Resultado(
                        planificador: plan, origen: o, destino: d, opciones: opciones,
                        pistasOrigen: Self.pistas(de: o, en: indice),
                        pistasDestino: Self.pistas(de: d, en: indice)
                    )
                }.value
                planificador = r.planificador
                planificadorDe = id
                origen = r.origen
                destino = r.destino
                pistasOrigen = r.pistasOrigen
                pistasDestino = r.pistasDestino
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
        if partes.count >= 3, let fl = Int(partes[2]) { nivel = fl }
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
