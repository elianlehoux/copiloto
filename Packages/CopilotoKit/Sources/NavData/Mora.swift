import Foundation

/// Altura mínima fuera de ruta (Grid MORA) de `earth_mora.dat`: en cada cuadro de 1° × 1°,
/// la altura que deja al menos 1.000 ft (2.000 ft en montaña) sobre el terreno y los obstáculos.
public struct MoraGrid: Sendable {
    /// Clave: latitud y longitud de la esquina suroeste del cuadro. Valor en pies.
    var cells: [Int: Int]

    static func key(_ lat: Int, _ lon: Int) -> Int { (lat + 90) * 1_000 + (lon + 180) }

    public var count: Int { cells.count }

    /// MORA del cuadro donde está el punto, en pies.
    public func feet(at c: Coordinate) -> Int? {
        cells[Self.key(Int(floor(c.latitude)), Int(floor(c.longitude)))]
    }

    /// MORA a lo largo de un recorrido, cada `stepNm` millas: distancia desde el inicio y pies.
    public func profile(along path: [Coordinate], stepNm: Double = 5) -> [(distanceNm: Double, feet: Int)] {
        var result: [(Double, Int)] = []
        var offset = 0.0
        for (a, b) in zip(path, path.dropFirst()) {
            let length = Geo.distanceNm(a, b)
            let n = max(1, Int((length / stepNm).rounded(.up)))
            for i in 0..<n {
                let t = Double(i) / Double(n)
                let p = Coordinate(latitude: a.latitude + (b.latitude - a.latitude) * t,
                                   longitude: a.longitude + (b.longitude - a.longitude) * t)
                if let ft = feet(at: p) { result.append((offset + length * t, ft)) }
            }
            offset += length
        }
        if let last = path.last, let ft = feet(at: last) { result.append((offset, ft)) }
        return result
    }
}

/// Lector de `earth_mora.dat` (formato XP 1150): cada fila trae la latitud y la longitud
/// de la esquina suroeste del primer cuadro y 30 valores en cientos de pies, hacia el este.
public enum MoraParser {
    public static func parse(_ data: Data) -> MoraGrid {
        var cells: [Int: Int] = [:]
        let text = String(decoding: data, as: UTF8.self)
        for line in text.split(whereSeparator: \.isNewline) {
            let f = line.split(separator: " ", omittingEmptySubsequences: true)
            guard f.count >= 3, let lat = Int(f[0]), let lon = Int(f[1]) else { continue }
            for (i, value) in f.dropFirst(2).enumerated() {
                guard let hundreds = Int(value), hundreds > 0 else { continue }
                var cellLon = lon + i
                if cellLon >= 180 { cellLon -= 360 }
                cells[MoraGrid.key(lat, cellLon)] = hundreds * 100
            }
        }
        return MoraGrid(cells: cells)
    }

    public static func parse(contentsOf url: URL) throws -> MoraGrid {
        parse(try Data(contentsOf: url, options: .mappedIfSafe))
    }
}
