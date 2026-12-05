import AppKit
import CoreLocation
import NavData
import Observation
import XPlaneBridge

/// Estado de cada prueba de la fase 0.
enum EstadoPrueba: Equatable {
    case pendiente(String)
    case enCurso(String)
    case ok(String, [String])
    case error(String)
}

/// Un punto para dibujar en el mapa.
struct PuntoMapa: Identifiable, Sendable {
    let id: String
    let ident: String
    let latitud: Double
    let longitud: Double

    var coordenada: CLLocationCoordinate2D { .init(latitude: latitud, longitude: longitud) }
}

@MainActor
@Observable
final class PruebasModel {
    private static let claveCarpeta = "carpetaXPlane"

    var carpetaXPlane: URL?
    var datos: EstadoPrueba = .pendiente("Elegí la carpeta de X-Plane 12 para leer sus datos de navegación.")
    var conexion: EstadoPrueba = .pendiente("Abrí X-Plane con un vuelo cargado y tocá Conectar.")
    var puntosCercanos: [PuntoMapa] = []
    var posicion: AircraftPosition?
    var conectado: Bool { sondeo != nil }

    private var sondeo: Task<Void, Never>?

    init() {
        if let guardada = UserDefaults.standard.string(forKey: Self.claveCarpeta) {
            carpetaXPlane = URL(fileURLWithPath: guardada, isDirectory: true)
        } else {
            let steam = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/Steam/steamapps/common/X-Plane 12", isDirectory: true)
            if FileManager.default.fileExists(atPath: steam.appendingPathComponent("Resources").path) {
                carpetaXPlane = steam
            }
        }
    }

    // MARK: - Prueba 1: datos de navegación

    func elegirCarpeta() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.message = "Elegí la carpeta de X-Plane 12 (la que tiene Resources y Custom Data)."
        panel.prompt = "Usar esta carpeta"
        if let actual = carpetaXPlane { panel.directoryURL = actual }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        carpetaXPlane = url
        UserDefaults.standard.set(url.path, forKey: Self.claveCarpeta)
        leerDatos()
    }

    func leerDatos() {
        guard let carpeta = carpetaXPlane else {
            elegirCarpeta()
            return
        }
        datos = .enCurso("Leyendo puntos, aerovías y procedimientos…")
        Task {
            do {
                let (reporte, puntos) = try await Task.detached(priority: .userInitiated) {
                    let reporte = try NavDataProbe.run(xplaneRoot: carpeta, airport: "SABE")
                    let puntos = reporte.fixes
                        .filter { $0.isEnroute && RutaDemo.latitudes.contains($0.coordinate.latitude) && RutaDemo.longitudes.contains($0.coordinate.longitude) }
                        .prefix(800)
                        .map { PuntoMapa(id: "\($0.ident)-\($0.region)", ident: $0.ident, latitud: $0.coordinate.latitude, longitud: $0.coordinate.longitude) }
                    return (reporte, Array(puntos))
                }.value
                puntosCercanos = puntos
                datos = .ok("Datos leídos", Self.resumen(reporte, puntosEnMapa: puntos.count))
            } catch {
                puntosCercanos = []
                datos = .error(String(describing: error))
            }
        }
    }

    private static func resumen(_ r: NavDataReport, puntosEnMapa: Int) -> [String] {
        let origen = r.source.origin == .custom ? "Custom Data (actualizados)" : "los que trae X-Plane"
        var lineas = [
            "Fuente: \(origen)",
            "Ciclo AIRAC: \(r.cycle ?? "sin dato")",
            "Puntos: \(r.fixes.count.formatted()) en \(segundos(r.fixesSeconds))",
            "Aerovías: \(r.airwayCount.formatted()) (\(r.airwaySegments.count.formatted()) tramos) en \(segundos(r.airwaysSeconds))",
            "Aeropuertos con procedimientos: \(r.cifpAirportCount.formatted())",
            "Puntos en el mapa: \(puntosEnMapa)",
        ]
        if let sabe = r.airport {
            lineas.append("SABE: \(sabe.sids.count) SID, \(sabe.stars.count) STAR, \(sabe.approaches.count) aproximaciones")
        } else {
            lineas.append("SABE: sin archivo de procedimientos")
        }
        return lineas
    }

    private static func segundos(_ valor: Double) -> String {
        valor.formatted(.number.precision(.fractionLength(2))) + " s"
    }

    // MARK: - Prueba 2: conexión con X-Plane

    func conectar() {
        desconectar()
        conexion = .enCurso("Buscando X-Plane en localhost:8086…")
        let api = XPlaneWebAPI()
        sondeo = Task { [weak self] in
            var version: String?
            var ids: [String: Int]?
            var titulo = "Conectado"
            while !Task.isCancelled {
                do {
                    if version == nil {
                        let caps = try await api.capabilities()
                        version = caps.bestVersion
                        titulo = "X-Plane \(caps.xplaneVersion ?? "12.1") · API \(caps.apiVersions.joined(separator: ", "))"
                    }
                    guard let version else { throw XPlaneError.unexpectedResponse("sin versión de API conocida") }
                    let (posicion, nuevos) = try await api.aircraftPosition(version: version, ids: ids)
                    ids = nuevos
                    self?.posicion = posicion
                    self?.conexion = .ok(titulo, [
                        String(format: "Posición: %.4f, %.4f", posicion.latitude, posicion.longitude),
                        String(format: "Altura: %.0f ft · Rumbo: %.0f°", posicion.altitudeFt, posicion.headingTrue),
                        String(format: "Velocidad sobre el terreno: %.0f nudos", posicion.groundSpeedKt),
                    ])
                } catch {
                    self?.posicion = nil
                    self?.conexion = .error(String(describing: error))
                    ids = nil
                    version = nil
                }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func desconectar() {
        sondeo?.cancel()
        sondeo = nil
        posicion = nil
    }

    // MARK: - Prueba 3: IA

    static let comandoIA = "cd ~/copiloto-xplane/ai-bridge && npm install && npm run prueba"

    func copiarComandoIA() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Self.comandoIA, forType: .string)
    }
}
