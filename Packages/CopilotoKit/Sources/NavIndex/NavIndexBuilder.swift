import Foundation
import NavData

extension NavIndex {
    /// Huella de los datos de X-Plane: si cambia (nuevo ciclo AIRAC, actualización de X-Plane,
    /// datos de Navigraph), hay que armar el índice de nuevo. Solo mira tamaño y fecha de los archivos.
    public static func signature(xplaneRoot: URL) throws -> String {
        let source = try NavDataLocator.locate(xplaneRoot: xplaneRoot)
        let files = [
            source.fixFile, source.airwayFile, source.navaidFile,
            NavDataLocator.globalAirportsFile(xplaneRoot: xplaneRoot),
        ]
        let parts = files.map { url -> String in
            let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
            let size = (attrs?[.size] as? NSNumber)?.intValue ?? -1
            let date = (attrs?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
            return "\(url.lastPathComponent):\(size):\(Int(date))"
        }
        return "v\(schemaVersion)|\(source.origin.rawValue)|" + parts.joined(separator: "|")
    }

    /// Si el índice en `url` existe y corresponde a los datos actuales de X-Plane.
    public static func isUpToDate(at url: URL, xplaneRoot: URL) -> Bool {
        guard let index = try? NavIndex(url: url), let current = try? signature(xplaneRoot: xplaneRoot) else {
            return false
        }
        return index.info.signature == current
    }

    /// Arma el índice leyendo los datos de X-Plane. Escribe en un archivo temporal y lo
    /// reemplaza al final, así nunca queda un índice a medias.
    @discardableResult
    public static func build(
        xplaneRoot: URL,
        to url: URL,
        progress: (String) -> Void = { _ in }
    ) throws -> NavIndexInfo {
        let source = try NavDataLocator.locate(xplaneRoot: xplaneRoot)
        let signature = try signature(xplaneRoot: xplaneRoot)

        progress("Leyendo puntos")
        let fixes = try FixParser.parse(contentsOf: source.fixFile)
        progress("Leyendo aerovías")
        let airways = try AirwayParser.parse(contentsOf: source.airwayFile)
        progress("Leyendo radioayudas")
        let navaids = try NavaidParser.parse(contentsOf: source.navaidFile)
        progress("Leyendo aeropuertos")
        let aptFile = NavDataLocator.globalAirportsFile(xplaneRoot: xplaneRoot)
        let airports = FileManager.default.fileExists(atPath: aptFile.path)
            ? try AirportParser.parse(contentsOf: aptFile).airports
            : []

        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let temp = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).armando")
        try? FileManager.default.removeItem(at: temp)

        var unresolved = 0
        do {
            let db = try SQLiteDB(path: temp.path, readOnly: false)
            try db.execute("PRAGMA journal_mode = OFF; PRAGMA synchronous = OFF; PRAGMA page_size = 4096;")
            try createSchema(db)

            progress("Armando el índice")
            try db.transaction {
                let writer = try Writer(db: db)

                // Puntos usados por aerovías: se muestran antes con poco zoom.
                var onAirway = Set<String>()
                for s in airways.items {
                    onAirway.insert("\(s.from.ident)|\(s.from.region)")
                    onAirway.insert("\(s.to.ident)|\(s.to.region)")
                }

                // Coordenadas para resolver los extremos de las aerovías.
                var fixCoords: [String: Coordinate] = [:]
                var ndbCoords: [String: Coordinate] = [:]
                var vhfCoords: [String: Coordinate] = [:]

                // Argentina: denominación y designador oficiales de la ANAC.
                let anac = ANACAerodromos.emparejar(airports)

                for var a in airports {
                    guard let c = a.coordinate else { continue }
                    let oficial = anac[a.ident]
                    if let oficial { a.name = oficial.nombre }
                    let alterno = a.iata ?? (oficial.map(\.local).flatMap { $0 == a.ident ? nil : $0 })
                    let textoBusqueda = [a.city, oficial?.local].compactMap { $0 }.joined(separator: " ")
                    let rank: Int
                    switch a.kind {
                    case .heliport: rank = 1
                    case .seaplaneBase: rank = 5
                    case .land: rank = max(2, Int(a.longestRunwayM / (a.hasPavedRunway ? 1 : 4)))
                    }
                    let id = try writer.point(
                        kind: .airport, ident: a.ident, altIdent: alterno, name: a.name, region: a.region ?? "",
                        coordinate: c, detail: a.city, rank: rank, searchable: true, city: textoBusqueda.isEmpty ? nil : textoBusqueda
                    )
                    try writer.airport(a, pointID: id)
                }

                for n in navaids.items {
                    let kind: NavPoint.Kind
                    switch n.kind {
                    case .vor:
                        kind = .vor
                        vhfCoords["\(n.ident)|\(n.region)"] = n.coordinate
                        // Declinación con la que está alineado el VOR: sirve para pasar rumbos a magnéticos.
                        var v = n.extra
                        if v > 180 { v -= 360 }
                        try db.prepare("INSERT INTO variations VALUES (?, ?, ?)")
                            .run([.double(n.coordinate.latitude), .double(n.coordinate.longitude), .double(v)])
                    case .ndb:
                        kind = .ndb
                        ndbCoords["\(n.ident)|\(n.region)"] = n.coordinate
                    case .dmeStandalone:
                        kind = .dme
                        if vhfCoords["\(n.ident)|\(n.region)"] == nil {
                            vhfCoords["\(n.ident)|\(n.region)"] = n.coordinate
                        }
                    case .dme:
                        // DME junto a un VOR o ILS: no es un punto aparte, pero sirve para resolver aerovías (VOR/DME, TACAN).
                        if n.terminalArea == nil, vhfCoords["\(n.ident)|\(n.region)"] == nil {
                            vhfCoords["\(n.ident)|\(n.region)"] = n.coordinate
                        }
                        continue
                    default:
                        continue
                    }
                    try writer.point(
                        kind: kind, ident: n.ident, altIdent: nil, name: n.name, region: n.region,
                        coordinate: n.coordinate, detail: n.frequencyText, rank: max(1, n.rangeNm),
                        searchable: true, city: nil
                    )
                }

                for f in fixes.items {
                    let key = "\(f.ident)|\(f.region)"
                    if f.isEnroute || fixCoords[key] == nil { fixCoords[key] = f.coordinate }
                    try writer.point(
                        kind: f.isEnroute ? .fix : .terminalFix, ident: f.ident, altIdent: nil, name: f.name,
                        region: f.region, coordinate: f.coordinate, detail: f.terminalArea,
                        rank: f.isEnroute ? (onAirway.contains(key) ? 10 : 1) : 0, searchable: false, city: nil
                    )
                }

                func coordinate(of p: AirwayPoint) -> Coordinate? {
                    let key = "\(p.ident)|\(p.region)"
                    switch p.kind {
                    case .fix: return fixCoords[key]
                    case .ndb: return ndbCoords[key]
                    case .vhf: return vhfCoords[key]
                    }
                }
                for s in airways.items {
                    guard let a = coordinate(of: s.from), let b = coordinate(of: s.to) else {
                        unresolved += 1
                        continue
                    }
                    try writer.airway(s, from: a, to: b)
                }

                let meta: [(String, String)] = [
                    ("schema_version", String(schemaVersion)),
                    ("cycle", fixes.header?.cycle ?? ""),
                    ("origin", source.origin.rawValue),
                    ("signature", signature),
                    ("built_at", String(Date().timeIntervalSince1970)),
                    ("airports", String(airports.count)),
                    ("navaids", String(navaids.items.count)),
                    ("fixes", String(fixes.items.count)),
                    ("airway_segments", String(airways.items.count - unresolved)),
                    ("airway_unresolved", String(unresolved)),
                ]
                let stmt = try db.prepare("INSERT INTO meta (key, value) VALUES (?, ?)")
                for (k, v) in meta { try stmt.run([.text(k), .text(v)]) }
            }
            progress("Optimizando")
            try db.execute("""
                CREATE INDEX points_ident ON points(ident);
                CREATE INDEX points_alt ON points(alt_ident) WHERE alt_ident IS NOT NULL;
                CREATE INDEX airports_icao ON airports(icao);
                CREATE INDEX runways_airport ON runways(airport);
                CREATE INDEX ramps_airport ON ramps(airport);
                CREATE INDEX frequencies_airport ON frequencies(airport);
                INSERT INTO points_fts(points_fts) VALUES ('optimize');
                ANALYZE;
                """)
        }

        if FileManager.default.fileExists(atPath: url.path) {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temp)
        } else {
            try FileManager.default.moveItem(at: temp, to: url)
        }
        return try NavIndex(url: url).info
    }

    static func createSchema(_ db: SQLiteDB) throws {
        try db.execute("""
            CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT);
            CREATE TABLE points (
                id INTEGER PRIMARY KEY, kind INTEGER NOT NULL, ident TEXT NOT NULL, alt_ident TEXT,
                name TEXT, region TEXT, lat REAL NOT NULL, lon REAL NOT NULL, detail TEXT, rank INTEGER NOT NULL
            );
            CREATE VIRTUAL TABLE points_rtree USING rtree(id, min_lat, max_lat, min_lon, max_lon);
            CREATE VIRTUAL TABLE points_fts USING fts5(
                ident, name, city, content='', tokenize='unicode61 remove_diacritics 2', prefix='2 3'
            );
            CREATE TABLE airports (
                ident TEXT PRIMARY KEY, point_id INTEGER, name TEXT, kind INTEGER, elevation INTEGER,
                icao TEXT, iata TEXT, faa TEXT, city TEXT, state TEXT, country TEXT, region TEXT,
                datum_lat REAL, datum_lon REAL, transition_alt INTEGER, transition_level INTEGER, helipads INTEGER
            ) WITHOUT ROWID;
            CREATE TABLE runways (
                airport TEXT, idx INTEGER, width REAL, surface INTEGER, length REAL,
                ident1 TEXT, lat1 REAL, lon1 REAL, displaced1 REAL, overrun1 REAL,
                ident2 TEXT, lat2 REAL, lon2 REAL, displaced2 REAL, overrun2 REAL
            );
            CREATE TABLE ramps (airport TEXT, idx INTEGER, name TEXT, lat REAL, lon REAL, heading REAL, type TEXT, aircraft TEXT);
            CREATE TABLE frequencies (airport TEXT, idx INTEGER, kind INTEGER, khz INTEGER, name TEXT);
            CREATE TABLE airway_segments (
                id INTEGER PRIMARY KEY, names TEXT, from_ident TEXT, to_ident TEXT, from_region TEXT, to_region TEXT,
                lat1 REAL, lon1 REAL, lat2 REAL, lon2 REAL, level INTEGER, direction TEXT, base INTEGER, top INTEGER
            );
            CREATE VIRTUAL TABLE airway_rtree USING rtree(id, min_lat, max_lat, min_lon, max_lon);
            CREATE TABLE variations (lat REAL NOT NULL, lon REAL NOT NULL, variation REAL NOT NULL);
            """)
    }

    /// Sentencias preparadas para cargar todo dentro de una sola transacción.
    final class Writer {
        let point: Statement
        let pointTree: Statement
        let pointText: Statement
        let airportRow: Statement
        let runwayRow: Statement
        let rampRow: Statement
        let frequencyRow: Statement
        let airwayRow: Statement
        let airwayTree: Statement
        var nextPointID = 1
        var nextAirwayID = 1

        init(db: SQLiteDB) throws {
            point = try db.prepare("INSERT INTO points VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)")
            pointTree = try db.prepare("INSERT INTO points_rtree VALUES (?, ?, ?, ?, ?)")
            pointText = try db.prepare("INSERT INTO points_fts (rowid, ident, name, city) VALUES (?, ?, ?, ?)")
            airportRow = try db.prepare("INSERT OR IGNORE INTO airports VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)")
            runwayRow = try db.prepare("INSERT INTO runways VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)")
            rampRow = try db.prepare("INSERT INTO ramps VALUES (?, ?, ?, ?, ?, ?, ?, ?)")
            frequencyRow = try db.prepare("INSERT INTO frequencies VALUES (?, ?, ?, ?, ?)")
            airwayRow = try db.prepare("INSERT INTO airway_segments VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)")
            airwayTree = try db.prepare("INSERT INTO airway_rtree VALUES (?, ?, ?, ?, ?)")
        }

        @discardableResult
        func point(
            kind: NavPoint.Kind, ident: String, altIdent: String?, name: String, region: String,
            coordinate c: Coordinate, detail: String?, rank: Int, searchable: Bool, city: String?
        ) throws -> Int {
            let id = nextPointID
            nextPointID += 1
            try point.run([
                .int(id), .int(kind.rawValue), .text(ident.uppercased()), .optionalText(altIdent?.uppercased()),
                .text(name), .text(region), .double(c.latitude), .double(c.longitude), .optionalText(detail), .int(rank),
            ])
            try pointTree.run([.int(id), .double(c.latitude), .double(c.latitude), .double(c.longitude), .double(c.longitude)])
            if searchable {
                try pointText.run([.int(id), .text(ident), .text(name), .optionalText(city)])
            }
            return id
        }

        func airport(_ a: Airport, pointID: Int) throws {
            try airportRow.run([
                .text(a.ident), .int(pointID), .text(a.name), .int(a.kind.rawValue), .int(a.elevationFt),
                .optionalText(a.icao), .optionalText(a.iata), .optionalText(a.faa), .optionalText(a.city),
                .optionalText(a.state), .optionalText(a.country), .optionalText(a.region),
                a.datum.map { .double($0.latitude) } ?? .null, a.datum.map { .double($0.longitude) } ?? .null,
                a.transitionAltitudeFt.map { .int($0) } ?? .null, a.transitionLevelFt.map { .int($0) } ?? .null,
                .int(a.helipadCount),
            ])
            for (i, r) in a.runways.enumerated() where r.ends.count == 2 {
                let e1 = r.ends[0], e2 = r.ends[1]
                try runwayRow.run([
                    .text(a.ident), .int(i), .double(r.widthM), .int(r.surface), .double(r.lengthM),
                    .text(e1.ident), .double(e1.coordinate.latitude), .double(e1.coordinate.longitude),
                    .double(e1.displacedThresholdM), .double(e1.overrunM),
                    .text(e2.ident), .double(e2.coordinate.latitude), .double(e2.coordinate.longitude),
                    .double(e2.displacedThresholdM), .double(e2.overrunM),
                ])
            }
            for (i, r) in a.ramps.enumerated() {
                try rampRow.run([
                    .text(a.ident), .int(i), .text(r.name), .double(r.coordinate.latitude),
                    .double(r.coordinate.longitude), .double(r.headingTrue), .text(r.type),
                    .text(r.aircraftTypes.joined(separator: "|")),
                ])
            }
            for (i, f) in a.frequencies.enumerated() {
                try frequencyRow.run([.text(a.ident), .int(i), .int(f.kind.rawValue), .int(f.kHz), .text(f.name)])
            }
        }

        func airway(_ s: AirwaySegment, from a: Coordinate, to b: Coordinate) throws {
            let id = nextAirwayID
            nextAirwayID += 1
            try airwayRow.run([
                .int(id), .text(s.names.joined(separator: "-")), .text(s.from.ident), .text(s.to.ident),
                .text(s.from.region), .text(s.to.region),
                .double(a.latitude), .double(a.longitude), .double(b.latitude), .double(b.longitude),
                .int(s.level.rawValue), .text(s.direction.rawValue), .int(s.baseHundredsFt), .int(s.topHundredsFt),
            ])
            // Un tramo que cruza el antimeridiano se guarda con una caja que abarca todo: es raro y se filtra al dibujar.
            let crosses = abs(a.longitude - b.longitude) > 180
            try airwayTree.run([
                .int(id), .double(min(a.latitude, b.latitude)), .double(max(a.latitude, b.latitude)),
                .double(crosses ? -180 : min(a.longitude, b.longitude)), .double(crosses ? 180 : max(a.longitude, b.longitude)),
            ])
        }
    }
}
