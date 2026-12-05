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

    /// Solo se avisa a las vistas si de verdad cambió (cada aviso redibuja).
    private func poner(_ e: Estado) { if estado != e { estado = e } }
    private func poner(_ p: AircraftPosition?) { if posicion != p { posicion = p } }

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
                        self?.poner(.conectado("X-Plane \(caps.xplaneVersion ?? "12")"))
                    }
                    guard let version else { throw XPlaneError.unexpectedResponse("sin versión de API") }
                    let (p, nuevos) = try await api.aircraftPosition(version: version, ids: ids)
                    ids = nuevos
                    self?.poner(p)
                    espera = 1
                } catch let error as XPlaneError {
                    self?.poner(nil)
                    version = nil
                    ids = nil
                    switch error {
                    case .notRunning: self?.poner(.buscando)
                    case .incomingTrafficDisabled: self?.poner(.sinPermiso)
                    default: self?.poner(.error(String(describing: error)))
                    }
                } catch {
                    self?.poner(nil)
                    version = nil
                    ids = nil
                    self?.poner(.error(error.localizedDescription))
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
