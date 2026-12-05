import Foundation
import NavData
import NavIndex

/// Elige el aeropuerto alternativo: el más cercano al destino con pista suficiente para el avión.
/// Más adelante también mira el clima (que no esté cerrado por niebla, por ejemplo).
public enum AlternatePicker {
    public static func pick(for destination: String, excluding: Set<String> = [], minRunwayM: Double,
                            in index: NavIndex, minNm: Double = 25, maxNm: Double = 250) throws -> AlternateAirport? {
        guard let dest = try index.airport(destination), let dc = dest.coordinate else { return nil }
        let box = GeoBox(center: dc, latitudeDelta: maxNm / 60 * 2, longitudeDelta: maxNm / 60 * 2 / max(0.2, cos(dc.latitude * .pi / 180)))
        let candidates = try index.points(in: box, kinds: [.airport], minRank: Int(minRunwayM), limit: 300)
            .filter { $0.ident != destination && !excluding.contains($0.ident) }
            .map { ($0, Geo.distanceNm(dc, $0.coordinate)) }
            .filter { $0.1 >= minNm && $0.1 <= maxNm }
            .sorted { $0.1 < $1.1 }
        for (point, distance) in candidates {
            guard let apt = try index.airport(point.ident), apt.hasPavedRunway, apt.kind == .land,
                  let c = apt.coordinate else { continue }
            let longest = apt.longestRunwayM
            guard longest >= minRunwayM else { continue }
            return AlternateAirport(ident: apt.ident, name: apt.name, coordinate: c, elevationFt: apt.elevationFt,
                                    distanceNm: distance, longestRunwayM: longest)
        }
        return nil
    }
}
