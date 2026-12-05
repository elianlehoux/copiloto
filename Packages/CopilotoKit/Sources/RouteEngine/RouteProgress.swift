import Foundation
import NavData

/// Dónde va el avión respecto de la ruta: el próximo punto, cuánto falta y cuánto se corrió.
public struct RouteProgress: Hashable, Sendable {
    /// Índice en el recorrido del próximo punto.
    public var nextIndex: Int
    public var next: RouteWaypoint
    public var distanceToNextNm: Double
    /// Lo que falta hasta el destino, siguiendo la ruta.
    public var remainingNm: Double
    /// Distancia a la línea de la ruta: positiva a la derecha, negativa a la izquierda.
    public var crossTrackNm: Double

    /// `nil` si el recorrido tiene menos de dos puntos.
    public static func compute(path: [RouteWaypoint], position: Coordinate) -> RouteProgress? {
        guard path.count >= 2 else { return nil }
        // Plano local alrededor del avión, en NM: alcanza para tramos de unos cientos de millas.
        let cosLat = cos(position.latitude * .pi / 180)
        func xy(_ c: Coordinate) -> (Double, Double) {
            var dLon = c.longitude - position.longitude
            if dLon > 180 { dLon -= 360 } else if dLon < -180 { dLon += 360 }
            return (dLon * 60 * cosLat, (c.latitude - position.latitude) * 60)
        }
        var best: (leg: Int, distance: Double, cross: Double)?
        for i in 0..<(path.count - 1) {
            let a = xy(path[i].coordinate), b = xy(path[i + 1].coordinate)
            let dx = b.0 - a.0, dy = b.1 - a.1
            let len2 = dx * dx + dy * dy
            // El avión está en (0, 0).
            let t = len2 > 0 ? max(0, min(1, (-a.0 * dx - a.1 * dy) / len2)) : 0
            let px = a.0 + t * dx, py = a.1 + t * dy
            let distance = (px * px + py * py).squareRoot()
            let cross = len2 > 0 ? (dx * (0 - a.1) - dy * (0 - a.0)) / len2.squareRoot() : 0
            // Ante un empate (cerca de un punto), gana el tramo que sigue.
            if best == nil || distance <= best!.distance + 0.05 {
                best = (i, distance, -cross)
            }
        }
        guard let leg = best else { return nil }
        let nextIndex = leg.leg + 1
        let toNext = Geo.distanceNm(position, path[nextIndex].coordinate)
        var remaining = toNext
        for j in nextIndex..<(path.count - 1) {
            remaining += Geo.distanceNm(path[j].coordinate, path[j + 1].coordinate)
        }
        return RouteProgress(nextIndex: nextIndex, next: path[nextIndex], distanceToNextNm: toNext,
                             remainingNm: remaining, crossTrackNm: leg.cross)
    }
}
