import Foundation
import NavData

/// Un punto que se puede buscar o dibujar en el mapa: aeropuerto, radioayuda o punto de notificación.
public struct NavPoint: Hashable, Sendable, Identifiable {
    public enum Kind: Int, Sendable, CaseIterable {
        case airport = 1
        case vor = 2
        case ndb = 3
        case dme = 4
        /// Punto en ruta (de aerovías y planes).
        case fix = 5
        /// Punto de un procedimiento de un aeropuerto (SID, STAR, aproximación).
        case terminalFix = 6
    }

    public var id: Int
    public var kind: Kind
    public var ident: String
    public var name: String
    public var region: String
    public var coordinate: Coordinate
    /// Frecuencia para radioayudas, ciudad para aeropuertos.
    public var detail: String?
    /// Importancia para decidir qué mostrar con poco zoom: largo de pista en metros para
    /// aeropuertos, alcance para radioayudas, 10 para puntos usados por aerovías.
    public var rank: Int
    /// IATA, o el designador local de la ANAC para aeródromos argentinos sin IATA ("VIC").
    public var altIdent: String? = nil
}

/// Un tramo de aerovía listo para dibujar.
public struct AirwayLine: Hashable, Sendable, Identifiable {
    public var id: Int
    public var names: [String]
    public var from: String
    public var to: String
    public var fromCoordinate: Coordinate
    public var toCoordinate: Coordinate
    /// true: aerovía alta (jet), false: baja (victor).
    public var isHigh: Bool
    public var baseFL: Int
    public var topFL: Int
}

/// Un rectángulo de latitud y longitud. Si `minLongitude > maxLongitude` cruza el antimeridiano.
public struct GeoBox: Hashable, Sendable {
    public var minLatitude: Double
    public var maxLatitude: Double
    public var minLongitude: Double
    public var maxLongitude: Double

    public init(minLatitude: Double, maxLatitude: Double, minLongitude: Double, maxLongitude: Double) {
        self.minLatitude = minLatitude
        self.maxLatitude = maxLatitude
        self.minLongitude = minLongitude
        self.maxLongitude = maxLongitude
    }

    public init(center: Coordinate, latitudeDelta: Double, longitudeDelta: Double) {
        func wrap(_ lon: Double) -> Double {
            var l = lon
            while l > 180 { l -= 360 }
            while l < -180 { l += 360 }
            return l
        }
        self.init(
            minLatitude: max(-90, center.latitude - latitudeDelta / 2),
            maxLatitude: min(90, center.latitude + latitudeDelta / 2),
            minLongitude: longitudeDelta >= 360 ? -180 : wrap(center.longitude - longitudeDelta / 2),
            maxLongitude: longitudeDelta >= 360 ? 180 : wrap(center.longitude + longitudeDelta / 2)
        )
    }

    /// Partes sin cruzar el antimeridiano (una o dos).
    var parts: [GeoBox] {
        guard minLongitude > maxLongitude else { return [self] }
        return [
            GeoBox(minLatitude: minLatitude, maxLatitude: maxLatitude, minLongitude: minLongitude, maxLongitude: 180),
            GeoBox(minLatitude: minLatitude, maxLatitude: maxLatitude, minLongitude: -180, maxLongitude: maxLongitude),
        ]
    }
}

/// Datos sobre el índice armado.
public struct NavIndexInfo: Hashable, Sendable {
    public var schemaVersion: Int
    public var cycle: String?
    public var origin: String
    public var signature: String
    public var builtAt: Date
    public var airportCount: Int
    public var navaidCount: Int
    public var fixCount: Int
    public var airwaySegmentCount: Int
    public var unresolvedAirwaySegments: Int
}

public enum NavIndexError: Error, CustomStringConvertible {
    case incompatible(found: Int)

    public var description: String {
        switch self {
        case .incompatible(let found):
            return "El índice es de una versión vieja (\(found)); hay que armarlo de nuevo."
        }
    }
}

/// Índice de los datos de navegación en SQLite: búsqueda por código o nombre, puntos y
/// aerovías por zona del mapa, y aeropuertos completos. Se arma una vez por cada versión
/// de los datos de X-Plane (tarda unos segundos) y después abre al instante.
public final class NavIndex: @unchecked Sendable {
    public static let schemaVersion = 4

    let db: SQLiteDB
    private let lock = NSLock()
    public let info: NavIndexInfo

    /// Abre un índice ya armado, solo lectura.
    public init(url: URL) throws {
        db = try SQLiteDB(path: url.path, readOnly: true)
        var meta: [String: String] = [:]
        try db.prepare("SELECT key, value FROM meta").query { row in
            meta[row.text(0) ?? ""] = row.text(1)
        }
        let version = Int(meta["schema_version"] ?? "") ?? 0
        guard version == NavIndex.schemaVersion else { throw NavIndexError.incompatible(found: version) }
        info = NavIndexInfo(
            schemaVersion: version,
            cycle: meta["cycle"],
            origin: meta["origin"] ?? "",
            signature: meta["signature"] ?? "",
            builtAt: Date(timeIntervalSince1970: Double(meta["built_at"] ?? "") ?? 0),
            airportCount: Int(meta["airports"] ?? "") ?? 0,
            navaidCount: Int(meta["navaids"] ?? "") ?? 0,
            fixCount: Int(meta["fixes"] ?? "") ?? 0,
            airwaySegmentCount: Int(meta["airway_segments"] ?? "") ?? 0,
            unresolvedAirwaySegments: Int(meta["airway_unresolved"] ?? "") ?? 0
        )
    }

    private func locked<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    static let pointColumns = "p.id, p.kind, p.ident, p.name, p.region, p.lat, p.lon, p.detail, p.rank, p.alt_ident"

    static func point(_ row: Statement.Row) -> NavPoint? {
        guard let kind = NavPoint.Kind(rawValue: row.int(1)) else { return nil }
        return NavPoint(
            id: row.int(0),
            kind: kind,
            ident: row.text(2) ?? "",
            name: row.text(3) ?? "",
            region: row.text(4) ?? "",
            coordinate: Coordinate(latitude: row.double(5), longitude: row.double(6)),
            detail: row.text(7),
            rank: row.int(8),
            altIdent: row.text(9)
        )
    }

    // MARK: Mapa

    /// Puntos dentro de una zona, los más importantes primero.
    public func points(in box: GeoBox, kinds: Set<NavPoint.Kind>, minRank: Int = 0, limit: Int = 500) throws -> [NavPoint] {
        guard !kinds.isEmpty else { return [] }
        let kindList = kinds.map { String($0.rawValue) }.joined(separator: ",")
        let sql = """
            SELECT \(NavIndex.pointColumns) FROM points_rtree r JOIN points p ON p.id = r.id
            WHERE r.min_lat >= ? AND r.max_lat <= ? AND r.min_lon >= ? AND r.max_lon <= ?
              AND p.kind IN (\(kindList)) AND p.rank >= ?
            ORDER BY p.rank DESC LIMIT ?
            """
        return try locked {
            var result: [NavPoint] = []
            let stmt = try db.prepare(sql)
            for part in box.parts {
                try stmt.query([
                    .double(part.minLatitude), .double(part.maxLatitude),
                    .double(part.minLongitude), .double(part.maxLongitude),
                    .int(minRank), .int(limit),
                ]) { row in
                    if let p = NavIndex.point(row) { result.append(p) }
                }
            }
            if result.count > limit {
                result.sort { $0.rank > $1.rank }
                result.removeLast(result.count - limit)
            }
            return result
        }
    }

    /// Tramos de aerovía que tocan una zona. `high`: nil para todas, true altas, false bajas.
    public func airways(in box: GeoBox, high: Bool? = nil, limit: Int = 2000) throws -> [AirwayLine] {
        var sql = """
            SELECT a.id, a.names, a.from_ident, a.to_ident, a.lat1, a.lon1, a.lat2, a.lon2, a.level, a.base, a.top
            FROM airway_rtree r JOIN airway_segments a ON a.id = r.id
            WHERE r.max_lat >= ? AND r.min_lat <= ? AND r.max_lon >= ? AND r.min_lon <= ?
            """
        if let high { sql += " AND a.level = \(high ? 2 : 1)" }
        sql += " LIMIT ?"
        return try locked {
            var result: [AirwayLine] = []
            let stmt = try db.prepare(sql)
            for part in box.parts {
                try stmt.query([
                    .double(part.minLatitude), .double(part.maxLatitude),
                    .double(part.minLongitude), .double(part.maxLongitude), .int(limit),
                ]) { row in
                    result.append(AirwayLine(
                        id: row.int(0),
                        names: (row.text(1) ?? "").split(separator: "-").map(String.init),
                        from: row.text(2) ?? "",
                        to: row.text(3) ?? "",
                        fromCoordinate: Coordinate(latitude: row.double(4), longitude: row.double(5)),
                        toCoordinate: Coordinate(latitude: row.double(6), longitude: row.double(7)),
                        isHigh: row.int(8) == 2,
                        baseFL: row.int(9),
                        topFL: row.int(10)
                    ))
                }
            }
            return result
        }
    }

    // MARK: Rutas

    /// Un tramo de aerovía con todo lo necesario para armar el grafo de rutas.
    public struct AirwaySegmentRecord: Sendable {
        public var names: [String]
        public var fromIdent: String
        public var fromRegion: String
        public var toIdent: String
        public var toRegion: String
        public var from: Coordinate
        public var to: Coordinate
        public var isHigh: Bool
        /// "N" en los dos sentidos, "F" solo de `from` a `to`, "B" solo de `to` a `from`.
        public var direction: String
        public var baseFL: Int
        public var topFL: Int
    }

    /// Todos los tramos de aerovía (unos 110 mil con los datos de fábrica).
    public func allAirwaySegments() throws -> [AirwaySegmentRecord] {
        try locked {
            var result: [AirwaySegmentRecord] = []
            result.reserveCapacity(info.airwaySegmentCount)
            try db.prepare("""
                SELECT names, from_ident, from_region, to_ident, to_region, lat1, lon1, lat2, lon2, level, direction, base, top
                FROM airway_segments
                """).query { row in
                result.append(AirwaySegmentRecord(
                    names: (row.text(0) ?? "").split(separator: "-").map(String.init),
                    fromIdent: row.text(1) ?? "", fromRegion: row.text(2) ?? "",
                    toIdent: row.text(3) ?? "", toRegion: row.text(4) ?? "",
                    from: Coordinate(latitude: row.double(5), longitude: row.double(6)),
                    to: Coordinate(latitude: row.double(7), longitude: row.double(8)),
                    isHigh: row.int(9) == 2, direction: row.text(10) ?? "N",
                    baseFL: row.int(11), topFL: row.int(12)
                ))
            }
            return result
        }
    }

    /// Declinación magnética cerca de un lugar (este positivo), según los VOR más cercanos.
    /// Rumbo magnético = rumbo verdadero − declinación.
    public func magneticVariation(at c: Coordinate) -> Double? {
        try? locked {
            var values: [Double] = []
            let scale = cos(c.latitude * .pi / 180)
            try db.prepare("""
                SELECT variation FROM variations
                WHERE lat BETWEEN ? AND ? AND lon BETWEEN ? AND ?
                ORDER BY (lat - ?) * (lat - ?) + (lon - ?) * (lon - ?) * ? LIMIT 3
                """).query([.double(c.latitude - 5), .double(c.latitude + 5), .double(c.longitude - 7), .double(c.longitude + 7),
                            .double(c.latitude), .double(c.latitude), .double(c.longitude), .double(c.longitude), .double(scale * scale)]) { row in
                values.append(row.double(0))
            }
            return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
    }

    /// Un punto por código y región OACI (los procedimientos los nombran así).
    /// Si hay varios con el mismo código, prefiere puntos en ruta y VOR.
    public func waypoint(ident: String, region: String?) throws -> NavPoint? {
        try locked {
            var found: NavPoint?
            let sql = region == nil
                ? "SELECT \(NavIndex.pointColumns) FROM points p WHERE p.ident = ? AND p.kind <> 1 ORDER BY p.kind = 6, p.kind LIMIT 1"
                : "SELECT \(NavIndex.pointColumns) FROM points p WHERE p.ident = ? AND p.region = ? AND p.kind <> 1 ORDER BY p.kind = 6, p.kind LIMIT 1"
            let values: [SQLValue] = region == nil ? [.text(ident.uppercased())] : [.text(ident.uppercased()), .text(region!)]
            try db.prepare(sql).query(values) { row in found = NavIndex.point(row) }
            return found
        }
    }

    // MARK: Búsqueda

    /// Busca por código ("SABE", "AEP", "ATOVO") o por nombre ("aeroparque", "cordoba").
    /// Primero coincidencias exactas de código, después códigos que empiezan igual, después nombres.
    public func search(_ text: String, near: Coordinate? = nil, limit: Int = 20) throws -> [NavPoint] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        let upper = query.uppercased()
        let tokens = NavIndex.searchTokens(query)

        return try locked {
            var seen = Set<Int>()
            var exact: [NavPoint] = []
            var prefix: [NavPoint] = []
            var byName: [NavPoint] = []

            if !upper.contains(" ") {
                // Código exacto (incluye IATA de aeropuertos guardado en `alt_ident`).
                try db.prepare("""
                    SELECT \(NavIndex.pointColumns) FROM points p WHERE p.ident = ? OR p.alt_ident = ?
                    ORDER BY p.kind, p.rank DESC LIMIT 50
                    """).query([.text(upper), .text(upper)]) { row in
                    if let p = NavIndex.point(row), seen.insert(p.id).inserted { exact.append(p) }
                }
                // Códigos que empiezan igual.
                try db.prepare("""
                    SELECT \(NavIndex.pointColumns) FROM points p WHERE p.ident > ? AND p.ident < ?
                    ORDER BY p.kind, p.rank DESC LIMIT ?
                    """).query([.text(upper), .text(upper + "\u{7F}"), .int(limit * 2)]) { row in
                    if let p = NavIndex.point(row), seen.insert(p.id).inserted { prefix.append(p) }
                }
            }
            if !tokens.isEmpty {
                let match = tokens.map { "\"\($0)\"*" }.joined(separator: " ")
                try db.prepare("""
                    SELECT \(NavIndex.pointColumns) FROM points_fts f JOIN points p ON p.id = f.rowid
                    WHERE points_fts MATCH ? ORDER BY p.kind, p.rank DESC LIMIT ?
                    """).query([.text(match), .int(near == nil ? limit * 2 : max(limit * 2, 400))]) { row in
                    // Con punto de referencia se traen más, así un aeródromo chico cercano (Rafaela)
                    // no queda afuera por los grandes del otro lado del mundo antes de ordenar por distancia.
                    if let p = NavIndex.point(row), seen.insert(p.id).inserted { byName.append(p) }
                }
            }

            func ordered(_ list: [NavPoint]) -> [NavPoint] {
                list.sorted { NavIndex.relevance($0, near: near) > NavIndex.relevance($1, near: near) }
            }
            return Array((ordered(exact) + ordered(prefix) + ordered(byName)).prefix(limit))
        }
    }

    /// Puntaje para ordenar resultados: lo importante primero (un aeropuerto grande gana a una
    /// pista de tierra) y, con un punto de referencia, lo lejano baja (Córdoba de Argentina
    /// antes que Córdoba de España si estás mirando Argentina). 1.000 m de pista pesan
    /// lo mismo que 1.000 NM de distancia.
    static func relevance(_ p: NavPoint, near: Coordinate?) -> Double {
        let importance = Double(p.kind == .airport ? p.rank : p.rank / 4) / 1_000
        guard let near else { return importance }
        return importance - Geo.distanceNm(p.coordinate, near) / 1_000
    }

    /// Palabras para la búsqueda por nombre, sin acentos ni signos.
    static func searchTokens(_ text: String) -> [String] {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
            .split { !$0.isLetter && !$0.isNumber }
            .map(String.init)
            .filter { !$0.isEmpty }
    }

    // MARK: Aeropuertos

    /// Un aeropuerto completo, con pistas, puestos y frecuencias.
    public func airport(_ ident: String) throws -> Airport? {
        let code = ident.uppercased()
        return try locked {
            var airport: Airport?
            try db.prepare("""
                SELECT ident, name, kind, elevation, icao, iata, faa, city, state, country, region,
                       datum_lat, datum_lon, transition_alt, transition_level, helipads
                FROM airports WHERE ident = ? OR icao = ? LIMIT 1
                """).query([.text(code), .text(code)]) { row in
                var a = Airport(
                    ident: row.text(0) ?? code,
                    name: row.text(1) ?? "",
                    kind: Airport.Kind(rawValue: row.int(2)) ?? .land,
                    elevationFt: row.int(3)
                )
                a.icao = row.text(4)
                a.iata = row.text(5)
                a.faa = row.text(6)
                a.city = row.text(7)
                a.state = row.text(8)
                a.country = row.text(9)
                a.region = row.text(10)
                if row.text(11) != nil {
                    a.datum = Coordinate(latitude: row.double(11), longitude: row.double(12))
                }
                a.transitionAltitudeFt = row.text(13) != nil ? row.int(13) : nil
                a.transitionLevelFt = row.text(14) != nil ? row.int(14) : nil
                a.helipadCount = row.int(15)
                airport = a
            }
            guard var a = airport else { return nil }
            try db.prepare("""
                SELECT width, surface, ident1, lat1, lon1, displaced1, overrun1, ident2, lat2, lon2, displaced2, overrun2
                FROM runways WHERE airport = ? ORDER BY idx
                """).query([.text(a.ident)]) { row in
                a.runways.append(Runway(widthM: row.double(0), surface: row.int(1), ends: [
                    RunwayEnd(ident: row.text(2) ?? "", coordinate: Coordinate(latitude: row.double(3), longitude: row.double(4)),
                              displacedThresholdM: row.double(5), overrunM: row.double(6)),
                    RunwayEnd(ident: row.text(7) ?? "", coordinate: Coordinate(latitude: row.double(8), longitude: row.double(9)),
                              displacedThresholdM: row.double(10), overrunM: row.double(11)),
                ]))
            }
            try db.prepare("SELECT name, lat, lon, heading, type, aircraft FROM ramps WHERE airport = ? ORDER BY idx")
                .query([.text(a.ident)]) { row in
                    a.ramps.append(Ramp(
                        name: row.text(0) ?? "",
                        coordinate: Coordinate(latitude: row.double(1), longitude: row.double(2)),
                        headingTrue: row.double(3),
                        type: row.text(4) ?? "",
                        aircraftTypes: (row.text(5) ?? "").split(separator: "|").map(String.init)
                    ))
                }
            try db.prepare("SELECT kind, khz, name FROM frequencies WHERE airport = ? ORDER BY idx")
                .query([.text(a.ident)]) { row in
                    if let kind = Frequency.Kind(rawValue: row.int(0)) {
                        a.frequencies.append(Frequency(kind: kind, kHz: row.int(1), name: row.text(2) ?? ""))
                    }
                }
            return a
        }
    }
}
