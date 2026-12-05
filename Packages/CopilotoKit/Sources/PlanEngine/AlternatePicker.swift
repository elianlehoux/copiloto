import Foundation
import NavData
import NavIndex

/// Elige el aeropuerto alternativo: el más cercano al destino con pista suficiente para el avión.
/// Más adelante también mira el clima (que no esté cerrado por niebla, por ejemplo).
public enum AlternatePicker {
    /// Entre los más cercanos, prefiere aeropuertos comerciales (con código IATA) y pistas largas:
    /// cada uno de esos puntos "acerca" el aeropuerto unas millas en la comparación.
    public static func pick(for destination: String, excluding: Set<String> = [], minRunwayM: Double,
                            in index: NavIndex, minNm: Double = 10, maxNm: Double = 250) throws -> AlternateAirport? {
        guard let dest = try index.airport(destination), let dc = dest.coordinate else { return nil }
        let box = GeoBox(center: dc, latitudeDelta: maxNm / 60 * 2, longitudeDelta: maxNm / 60 * 2 / max(0.2, cos(dc.latitude * .pi / 180)))
        let candidates = try index.points(in: box, kinds: [.airport], minRank: Int(minRunwayM), limit: 300)
            .filter { $0.ident != destination && !excluding.contains($0.ident) }
            .map { ($0, Geo.distanceNm(dc, $0.coordinate)) }
            .filter { $0.1 >= minNm && $0.1 <= maxNm }
            .sorted { $0.1 < $1.1 }
        var best: (AlternateAirport, Double)?
        for (point, distance) in candidates.prefix(20) {
            guard let apt = try index.airport(point.ident), apt.hasPavedRunway, apt.kind == .land,
                  let c = apt.coordinate else { continue }
            let longest = apt.longestRunwayM
            guard longest >= minRunwayM else { continue }
            let score = distance - (apt.iata == nil ? 0 : 40) - min(30, (longest - minRunwayM) / 50)
            if best == nil || score < best!.1 {
                best = (AlternateAirport(ident: apt.ident, name: apt.name, coordinate: c, elevationFt: apt.elevationFt,
                                         distanceNm: distance, longestRunwayM: longest), score)
            }
        }
        return best?.0
    }
}
