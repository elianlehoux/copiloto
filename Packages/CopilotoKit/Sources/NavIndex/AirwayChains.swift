import Foundation
import NavData

/// Tramos de aerovía unidos en líneas largas, para dibujar el mapa con pocas figuras.
/// Dibujar cada tramo por separado (cientos) hace que el mapa gaste mucha memoria y procesador.
public struct AirwayChain: Hashable, Sendable, Identifiable {
    public var id: Int
    /// true: aerovías altas (jet), false: bajas.
    public var isHigh: Bool
    public var coordinates: [Coordinate]
}

public enum AirwayChains {
    /// Une los tramos que comparten un extremo. Cada tramo queda en una sola línea;
    /// las líneas empiezan donde la red se abre (extremos impares) y después se cierran los ciclos.
    public static func stitch(_ lines: [AirwayLine]) -> [AirwayChain] {
        var chains: [AirwayChain] = []
        for high in [true, false] {
            let group = lines.filter { $0.isHigh == high }
            for coords in walk(group) {
                chains.append(AirwayChain(id: chains.count, isHigh: high, coordinates: coords))
            }
        }
        return chains
    }

    struct Key: Hashable {
        var lat: Int
        var lon: Int
        init(_ c: Coordinate) {
            lat = Int((c.latitude * 10_000).rounded())
            lon = Int((c.longitude * 10_000).rounded())
        }
    }

    static func walk(_ edges: [AirwayLine]) -> [[Coordinate]] {
        var adjacency: [Key: [Int]] = [:]
        for (i, e) in edges.enumerated() {
            adjacency[Key(e.fromCoordinate), default: []].append(i)
            adjacency[Key(e.toCoordinate), default: []].append(i)
        }
        var used = [Bool](repeating: false, count: edges.count)
        var result: [[Coordinate]] = []

        func follow(from start: Coordinate) -> [Coordinate]? {
            var here = start
            var coords = [start]
            while let next = adjacency[Key(here)]?.first(where: { !used[$0] }) {
                used[next] = true
                let e = edges[next]
                here = Key(e.fromCoordinate) == Key(here) ? e.toCoordinate : e.fromCoordinate
                coords.append(here)
            }
            return coords.count >= 2 ? coords : nil
        }

        // Primero desde los extremos con cantidad impar de tramos (puntas y cruces), en orden fijo.
        let odd = adjacency.filter { $0.value.count % 2 == 1 }.keys.sorted { ($0.lat, $0.lon) < ($1.lat, $1.lon) }
        for key in odd {
            guard let i = adjacency[key]?.first(where: { !used[$0] }) else { continue }
            let e = edges[i]
            let start = Key(e.fromCoordinate) == key ? e.fromCoordinate : e.toCoordinate
            while let chain = follow(from: start) { result.append(chain) }
        }
        // Lo que queda son ciclos.
        for (i, e) in edges.enumerated() where !used[i] {
            if let chain = follow(from: e.fromCoordinate) { result.append(chain) }
        }
        return result
    }
}
