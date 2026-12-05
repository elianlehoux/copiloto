import Foundation
import NavData
import NavIndex

/// La red de aerovías como grafo: cada punto es un nodo y cada tramo, una arista con su sentido.
/// Se arma una vez desde el índice (unos 100 ms) y se puede usar desde varios hilos.
public final class AirwayGraph: Sendable {
    public struct Node: Hashable, Sendable {
        public var ident: String
        public var region: String
        public var coordinate: Coordinate
    }

    struct Edge: Sendable {
        var to: Int32
        /// Índices en `airwayNames` de las aerovías que comparten este tramo.
        var airways: [Int32]
        var distanceNm: Float
        var isHigh: Bool
        var baseFL: Int16
        var topFL: Int16
    }

    public let nodes: [Node]
    let edges: [[Edge]]
    let airwayNames: [String]
    private let byKey: [String: Int]
    private let byIdent: [String: [Int]]
    /// Celdas de 1°×1° para buscar nodos cercanos rápido.
    private let cells: [Int: [Int]]

    public var edgeCount: Int { edges.reduce(0) { $0 + $1.count } }

    public static func load(from index: NavIndex) throws -> AirwayGraph {
        AirwayGraph(segments: try index.allAirwaySegments())
    }

    public init(segments: [NavIndex.AirwaySegmentRecord]) {
        var nodes: [Node] = []
        var byKey: [String: Int] = [:]
        var edges: [[Edge]] = []
        var names: [String] = []
        var nameIndex: [String: Int32] = [:]

        func node(_ ident: String, _ region: String, _ c: Coordinate) -> Int {
            let key = "\(ident)|\(region)"
            if let i = byKey[key] { return i }
            nodes.append(Node(ident: ident, region: region, coordinate: c))
            edges.append([])
            byKey[key] = nodes.count - 1
            return nodes.count - 1
        }
        func name(_ n: String) -> Int32 {
            if let i = nameIndex[n] { return i }
            names.append(n)
            nameIndex[n] = Int32(names.count - 1)
            return Int32(names.count - 1)
        }

        for s in segments {
            let a = node(s.fromIdent, s.fromRegion, s.from)
            let b = node(s.toIdent, s.toRegion, s.to)
            guard a != b else { continue }
            let airways = s.names.map(name)
            let d = Float(Geo.distanceNm(s.from, s.to))
            let base = Int16(clamping: s.baseFL), top = Int16(clamping: s.topFL)
            if s.direction != "B" {
                edges[a].append(Edge(to: Int32(b), airways: airways, distanceNm: d, isHigh: s.isHigh, baseFL: base, topFL: top))
            }
            if s.direction != "F" {
                edges[b].append(Edge(to: Int32(a), airways: airways, distanceNm: d, isHigh: s.isHigh, baseFL: base, topFL: top))
            }
        }

        var byIdent: [String: [Int]] = [:]
        var cells: [Int: [Int]] = [:]
        for (i, n) in nodes.enumerated() {
            byIdent[n.ident, default: []].append(i)
            cells[Self.cell(n.coordinate), default: []].append(i)
        }
        self.nodes = nodes
        self.edges = edges
        self.airwayNames = names
        self.byKey = byKey
        self.byIdent = byIdent
        self.cells = cells
    }

    static func cell(_ c: Coordinate) -> Int {
        let lat = Int((c.latitude + 90).rounded(.down))
        let lon = Int((c.longitude + 180).rounded(.down))
        return lat * 1000 + lon
    }

    public func node(ident: String, region: String?) -> Int? {
        if let region { return byKey["\(ident)|\(region)"] }
        return byIdent[ident]?.first
    }

    /// Nodos a menos de `radiusNm` de un punto, del más cercano al más lejano.
    public func nodes(near c: Coordinate, radiusNm: Double, limit: Int = 12) -> [(index: Int, distanceNm: Double)] {
        let span = Int((radiusNm / 60).rounded(.up)) + 1
        let lat0 = Int((c.latitude + 90).rounded(.down)), lon0 = Int((c.longitude + 180).rounded(.down))
        var found: [(Int, Double)] = []
        for dLat in -span...span {
            for dLon in -span * 2...span * 2 {
                let lon = (lon0 + dLon + 360) % 360
                guard let list = cells[(lat0 + dLat) * 1000 + lon] else { continue }
                for i in list {
                    let d = Geo.distanceNm(c, nodes[i].coordinate)
                    if d <= radiusNm { found.append((i, d)) }
                }
            }
        }
        found.sort { $0.1 < $1.1 }
        return found.prefix(limit).map { (index: $0.0, distanceNm: $0.1) }
    }

    func airwayName(_ i: Int32) -> String { airwayNames[Int(i)] }
}
