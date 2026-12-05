import Foundation
import NavData
import RouteEngine

/// Viento en un punto (dirección verdadera de donde viene).
public struct WindVector: Hashable, Sendable {
    public var coordinate: Coordinate
    public var directionDeg: Double
    public var speedKt: Double

    public init(coordinate: Coordinate, directionDeg: Double, speedKt: Double) {
        self.coordinate = coordinate
        self.directionDeg = directionDeg
        self.speedKt = speedKt
    }
}

public enum WindComponent {
    /// Componente del viento a lo largo de la ruta, promediado por la longitud de cada tramo.
    /// Positivo: viento de cola (se llega antes). Negativo: de frente.
    public static func along(path: [RouteWaypoint], winds: [WindVector]) -> Double {
        guard !winds.isEmpty, path.count >= 2 else { return 0 }
        var total = 0.0, weighted = 0.0
        for (a, b) in zip(path, path.dropFirst()) {
            let length = Geo.distanceNm(a.coordinate, b.coordinate)
            guard length > 0.1 else { continue }
            let mid = Coordinate(latitude: (a.coordinate.latitude + b.coordinate.latitude) / 2,
                                 longitude: (a.coordinate.longitude + b.coordinate.longitude) / 2)
            let wind = winds.min { Geo.distanceNm($0.coordinate, mid) < Geo.distanceNm($1.coordinate, mid) }!
            let track = Geo.initialCourse(a.coordinate, b.coordinate)
            // El viento "viene de" su dirección: de cola cuando sopla hacia donde vamos.
            let angle = (wind.directionDeg - track) * .pi / 180
            weighted += -wind.speedKt * cos(angle) * length
            total += length
        }
        return total > 0 ? weighted / total : 0
    }

    /// Puntos donde conviene pedir el viento: uno cada ~120 NM sobre la ruta, hasta `max`.
    public static func samplePoints(path: [RouteWaypoint], spacingNm: Double = 120, max: Int = 6) -> [Coordinate] {
        guard path.count >= 2 else { return path.map(\.coordinate) }
        var points: [Coordinate] = []
        var since = spacingNm / 2
        for (a, b) in zip(path, path.dropFirst()) {
            since += Geo.distanceNm(a.coordinate, b.coordinate)
            if since >= spacingNm, b.ident != path.last?.ident {
                points.append(b.coordinate)
                since = 0
            }
        }
        if points.isEmpty {
            let a = path.first!.coordinate, b = path.last!.coordinate
            points = [Coordinate(latitude: (a.latitude + b.latitude) / 2, longitude: (a.longitude + b.longitude) / 2)]
        }
        if points.count > max {
            let step = Double(points.count) / Double(max)
            points = (0..<max).map { points[Int(Double($0) * step)] }
        }
        return points
    }
}
