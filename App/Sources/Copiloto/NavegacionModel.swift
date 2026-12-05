import Foundation
import MapKit
import NavData
import NavIndex
import Observation
import SwiftUI

/// Datos de navegación para el mapa y el buscador, leídos del índice en SQLite.
@MainActor
@Observable
final class NavegacionModel {
    enum EstadoIndice: Equatable {
        case sinCarpeta
        case armando(String)
        case listo(String)
        case error(String)
    }

    var estado: EstadoIndice = .sinCarpeta
    private(set) var indice: NavIndex?

    // Mapa
    var camara: MapCameraPosition = .region(RutaDemo.region)
    private(set) var puntos: [NavPoint] = []
    /// Aerovías de la zona, unidas en líneas largas (pocas figuras en el mapa).
    private(set) var aerovias: [AirwayChain] = []
    private(set) var regionVisible: MKCoordinateRegion = RutaDemo.region
    private var tareaMapa: Task<Void, Never>?

    // Buscador
    var textoBusqueda = "" {
        didSet { if textoBusqueda != oldValue { buscar() } }
    }
    private(set) var resultados: [NavPoint] = []
    private var tareaBusqueda: Task<Void, Never>?

    // Selección
    private(set) var seleccionado: NavPoint?
    private(set) var aeropuerto: Airport?

    /// Dónde se guarda el índice: se rearma solo cuando cambian los datos de X-Plane.
    static var urlIndice: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Copiloto", isDirectory: true)
            .appendingPathComponent("indice-navegacion.sqlite")
    }

    // MARK: Índice

    func preparar(carpeta: URL?) {
        guard let carpeta else {
            estado = .sinCarpeta
            return
        }
        let url = Self.urlIndice
        estado = .armando("Revisando los datos de X-Plane…")
        Task {
            do {
                let indice = try await Task.detached(priority: .userInitiated) { () throws -> NavIndex in
                    if !NavIndex.isUpToDate(at: url, xplaneRoot: carpeta) {
                        try NavIndex.build(xplaneRoot: carpeta, to: url) { paso in
                            Task { @MainActor [weak self] in self?.estado = .armando(paso + "…") }
                        }
                    }
                    return try NavIndex(url: url)
                }.value
                self.indice = indice
                let info = indice.info
                estado = .listo("AIRAC \(info.cycle ?? "?") · \(info.airportCount.formatted()) aeropuertos")
                actualizarMapa()
                if !textoBusqueda.isEmpty { buscar() }
                abrirConParametrosDePrueba(indice)
            } catch {
                estado = .error(String(describing: error))
            }
        }
    }

    /// Para probar la app sin tocarla (capturas automáticas):
    /// `open --env COPILOTO_ELEGIR=SABE --env COPILOTO_BUSCAR=cordoba Copiloto.app`
    private func abrirConParametrosDePrueba(_ indice: NavIndex) {
        let env = ProcessInfo.processInfo.environment
        if let codigo = env["COPILOTO_ELEGIR"], let punto = try? indice.search(codigo, limit: 1).first {
            seleccionar(punto)
        }
        if let texto = env["COPILOTO_BUSCAR"] {
            textoBusqueda = texto
        }
    }

    // MARK: Mapa

    /// Lo llama el mapa cuando el usuario termina de moverlo.
    func regionCambio(_ region: MKCoordinateRegion) {
        regionVisible = region
        actualizarMapa()
    }

    /// Qué mostrar según el zoom: con el mapa lejos solo aeropuertos grandes; de cerca, todo.
    /// Cada grupo tiene su propio umbral de importancia y su propio tope, así los miles de
    /// pistas chicas no tapan a los aeropuertos que importan.
    struct Filtro: Equatable {
        struct Grupo: Equatable {
            var tipos: Set<NavPoint.Kind>
            var rangoMinimo: Int
            var limite: Int
        }

        var grupos: [Grupo]
        var aerovias: Bool?  // nil: no mostrar, true: solo altas, false: todas

        static func para(span: Double) -> Filtro {
            switch span {
            case 25...:
                return Filtro(grupos: [Grupo(tipos: [.airport], rangoMinimo: 3_000, limite: 200)], aerovias: nil)
            case 10..<25:
                return Filtro(grupos: [
                    Grupo(tipos: [.airport], rangoMinimo: 2_400, limite: 220),
                    Grupo(tipos: [.vor], rangoMinimo: 100, limite: 120),
                ], aerovias: true)
            case 4..<10:
                return Filtro(grupos: [
                    Grupo(tipos: [.airport], rangoMinimo: 1_500, limite: 250),
                    Grupo(tipos: [.vor, .ndb], rangoMinimo: 25, limite: 150),
                    Grupo(tipos: [.fix], rangoMinimo: 10, limite: 200),
                ], aerovias: false)
            case 1.2..<4:
                return Filtro(grupos: [
                    Grupo(tipos: [.airport], rangoMinimo: 600, limite: 250),
                    Grupo(tipos: [.vor, .ndb, .dme], rangoMinimo: 0, limite: 150),
                    Grupo(tipos: [.fix], rangoMinimo: 10, limite: 300),
                ], aerovias: false)
            default:
                return Filtro(grupos: [
                    Grupo(tipos: [.airport], rangoMinimo: 0, limite: 250),
                    Grupo(tipos: [.vor, .ndb, .dme], rangoMinimo: 0, limite: 150),
                    Grupo(tipos: [.fix, .terminalFix], rangoMinimo: 0, limite: 400),
                ], aerovias: false)
            }
        }
    }

    func actualizarMapa() {
        guard let indice else { return }
        let region = regionVisible
        tareaMapa?.cancel()
        tareaMapa = Task {
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            let span = max(region.span.latitudeDelta, region.span.longitudeDelta)
            let filtro = Filtro.para(span: span)
            // Un poco más grande que lo visible, para que al mover no aparezcan huecos.
            let caja = GeoBox(
                center: Coordinate(latitude: region.center.latitude, longitude: region.center.longitude),
                latitudeDelta: region.span.latitudeDelta * 1.3,
                longitudeDelta: region.span.longitudeDelta * 1.3
            )
            let resultado = await Task.detached(priority: .userInitiated) { () -> ([NavPoint], [AirwayChain]) in
                var puntos: [NavPoint] = []
                for grupo in filtro.grupos {
                    puntos += (try? indice.points(in: caja, kinds: grupo.tipos, minRank: grupo.rangoMinimo, limit: grupo.limite)) ?? []
                }
                // Los aeropuertos al final, para que se dibujen encima de los puntos.
                puntos.reverse()
                var lineas: [AirwayLine] = []
                if let soloAltas = filtro.aerovias {
                    lineas = (try? indice.airways(in: caja, high: soloAltas ? true : nil, limit: 900)) ?? []
                }
                return (puntos, AirwayChains.stitch(lineas))
            }.value
            guard !Task.isCancelled else { return }
            // Solo se reemplaza si cambió: cada cambio obliga al mapa a redibujar todo.
            if puntos != resultado.0 { puntos = resultado.0 }
            if aerovias != resultado.1 { aerovias = resultado.1 }
        }
    }

    // MARK: Buscador

    func buscar() {
        tareaBusqueda?.cancel()
        let texto = textoBusqueda
        guard let indice, !texto.trimmingCharacters(in: .whitespaces).isEmpty else {
            resultados = []
            return
        }
        let centro = Coordinate(latitude: regionVisible.center.latitude, longitude: regionVisible.center.longitude)
        tareaBusqueda = Task {
            try? await Task.sleep(for: .milliseconds(80))
            guard !Task.isCancelled else { return }
            let encontrados = await Task.detached(priority: .userInitiated) {
                (try? indice.search(texto, near: centro, limit: 12)) ?? []
            }.value
            guard !Task.isCancelled else { return }
            resultados = encontrados
        }
    }

    // MARK: Selección

    func seleccionar(_ punto: NavPoint, centrar: Bool = true) {
        seleccionado = punto
        aeropuerto = punto.kind == .airport ? (try? indice?.airport(punto.ident)) ?? nil : nil
        if centrar {
            let span = punto.kind == .airport ? 0.12 : 0.6
            withAnimation(.easeInOut(duration: 0.6)) {
                camara = .region(MKCoordinateRegion(
                    center: CLLocationCoordinate2D(latitude: punto.coordinate.latitude, longitude: punto.coordinate.longitude),
                    span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span)
                ))
            }
        }
    }

    func limpiarSeleccion() {
        seleccionado = nil
        aeropuerto = nil
    }
}

extension NavPoint.Kind {
    var nombre: String {
        switch self {
        case .airport: return "Aeropuerto"
        case .vor: return "VOR"
        case .ndb: return "NDB"
        case .dme: return "DME"
        case .fix: return "Punto en ruta"
        case .terminalFix: return "Punto de procedimiento"
        }
    }

    var simbolo: String {
        switch self {
        case .airport: return "airplane.circle.fill"
        case .vor: return "hexagon"
        case .ndb: return "circle.circle"
        case .dme: return "square"
        case .fix, .terminalFix: return "triangle"
        }
    }
}
