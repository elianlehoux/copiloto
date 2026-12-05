import Foundation
import NavData
import Observation
import RouteEngine
import XPlaneBridge

/// Conexión permanente con X-Plane: sabe si está abierto y dónde está el avión.
/// Solo lee (nunca abre X-Plane): pregunta cada 1 s si está conectado y cada 5 s si no.
@MainActor
@Observable
final class EnVivoModel {
    enum Estado: Equatable {
        case buscando
        case conectado(String)
        case sinPermiso
        case error(String)
    }

    private(set) var estado: Estado = .buscando
    private(set) var posicion: AircraftPosition?
    private var tarea: Task<Void, Never>?

    var conectado: Bool { if case .conectado = estado { return true } else { return false } }

    func empezar() {
        guard tarea == nil else { return }
        let api = XPlaneWebAPI(transport: URLSessionTransport(timeout: 3))
        tarea = Task { [weak self] in
            var version: String?
            var ids: [String: Int]?
            while !Task.isCancelled {
                var espera = 5.0
                do {
                    if version == nil {
                        let caps = try await api.capabilities()
                        version = caps.bestVersion
                        self?.estado = .conectado("X-Plane \(caps.xplaneVersion ?? "12")")
                    }
                    guard let version else { throw XPlaneError.unexpectedResponse("sin versión de API") }
                    let (p, nuevos) = try await api.aircraftPosition(version: version, ids: ids)
                    ids = nuevos
                    self?.posicion = p
                    espera = 1
                } catch let error as XPlaneError {
                    self?.posicion = nil
                    version = nil
                    ids = nil
                    switch error {
                    case .notRunning: self?.estado = .buscando
                    case .incomingTrafficDisabled: self?.estado = .sinPermiso
                    default: self?.estado = .error(String(describing: error))
                    }
                } catch {
                    self?.posicion = nil
                    version = nil
                    ids = nil
                    self?.estado = .error(error.localizedDescription)
                }
                try? await Task.sleep(for: .seconds(espera))
            }
        }
    }

    /// El avance sobre la ruta, si hay ruta y avión.
    func avance(en ruta: RouteOption?) -> RouteProgress? {
        guard let ruta, let p = posicion else { return nil }
        return RouteProgress.compute(path: ruta.fullPath, position: Coordinate(latitude: p.latitude, longitude: p.longitude))
    }
}
