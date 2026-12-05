import Foundation

/// Un extremo de un tramo de aerovía.
public struct AirwayPoint: Hashable, Sendable {
    public enum Kind: Int, Sendable {
        case ndb = 2
        case vhf = 3
        case fix = 11
    }

    public var ident: String
    public var region: String
    public var kind: Kind

    public init(ident: String, region: String, kind: Kind) {
        self.ident = ident
        self.region = region
        self.kind = kind
    }
}

/// Un tramo de aerovía entre dos puntos, de `earth_awy.dat`.
public struct AirwaySegment: Hashable, Sendable {
    public enum Direction: String, Sendable {
        /// Se puede volar en los dos sentidos.
        case both = "N"
        /// Solo del primer punto al segundo.
        case forward = "F"
        /// Solo del segundo punto al primero.
        case backward = "B"
    }

    public enum Level: Int, Sendable {
        case low = 1
        case high = 2
    }

    public var from: AirwayPoint
    public var to: AirwayPoint
    public var direction: Direction
    public var level: Level
    /// Altura mínima en cientos de pies (180 = 18.000 ft).
    public var baseHundredsFt: Int
    /// Altura máxima en cientos de pies.
    public var topHundredsFt: Int
    /// Aerovías que usan este tramo, por ejemplo ["UW10", "UL780"].
    public var names: [String]

    public init(from: AirwayPoint, to: AirwayPoint, direction: Direction, level: Level, baseHundredsFt: Int, topHundredsFt: Int, names: [String]) {
        self.from = from
        self.to = to
        self.direction = direction
        self.level = level
        self.baseHundredsFt = baseHundredsFt
        self.topHundredsFt = topHundredsFt
        self.names = names
    }
}

/// Lector de `earth_awy.dat` (formato XP AWY1100):
///
///     ABCDE K1 11 ABC K1 3 N 2 180 450 J13-J14
///
/// punto inicial, su región, su tipo (11 punto, 2 NDB, 3 VOR), punto final, región, tipo,
/// restricción de sentido, nivel (1 bajo, 2 alto), base, techo y nombres separados por guiones.
public enum AirwayParser {
    public static func parse(_ data: Data) -> ParseResult<AirwaySegment> {
        parseDatFile(data, parseLine: parseLine)
    }

    public static func parse(contentsOf url: URL) throws -> ParseResult<AirwaySegment> {
        parse(try TextLines.read(url))
    }

    static func parseLine(_ line: Substring) -> AirwaySegment? {
        let f = whitespaceFields(line)
        guard f.count >= 11,
              let fromKindRaw = Int(f[2]), let fromKind = AirwayPoint.Kind(rawValue: fromKindRaw),
              let toKindRaw = Int(f[5]), let toKind = AirwayPoint.Kind(rawValue: toKindRaw),
              let direction = AirwaySegment.Direction(rawValue: String(f[6])),
              let levelRaw = Int(f[7]), let level = AirwaySegment.Level(rawValue: levelRaw),
              let base = Int(f[8]), let top = Int(f[9])
        else { return nil }

        let names = f[10].split(separator: "-").map(String.init)
        guard !names.isEmpty else { return nil }
        return AirwaySegment(
            from: AirwayPoint(ident: String(f[0]), region: String(f[1]), kind: fromKind),
            to: AirwayPoint(ident: String(f[3]), region: String(f[4]), kind: toKind),
            direction: direction,
            level: level,
            baseHundredsFt: base,
            topHundredsFt: top,
            names: names
        )
    }
}
