import Foundation
import Testing
import NavData
@testable import NavIndex

/// Arma un índice nuevo con los datos inventados en una carpeta temporal.
func buildFixtureIndex() throws -> (NavIndex, URL) {
    let fixtures = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
    let root = fixtures.appendingPathComponent("XPlane", isDirectory: true)
    let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("navindex-\(UUID().uuidString)", isDirectory: true)
    let url = folder.appendingPathComponent("indice.sqlite")
    try NavIndex.build(xplaneRoot: root, to: url)
    return (try NavIndex(url: url), root)
}

@Suite("Índice de navegación")
struct NavIndexTests {
    @Test func armaYCuenta() throws {
        let (index, root) = try buildFixtureIndex()
        let info = index.info
        #expect(info.cycle == "2401")
        #expect(info.origin == "defaultData")
        #expect(info.airportCount == 3)
        #expect(info.navaidCount == 7)
        #expect(info.fixCount == 5)
        // ALFAA–BRAVO y BRAVO–CHARL se resuelven; BRAVO–SNT no (SNT no existe en los datos inventados).
        #expect(info.airwaySegmentCount == 2)
        #expect(info.unresolvedAirwaySegments == 1)
        #expect(info.signature == (try NavIndex.signature(xplaneRoot: root)))
    }

    @Test func buscaPorCodigoExactoYPrefijo() throws {
        let (index, _) = try buildFixtureIndex()
        let exact = try index.search("XPRU")
        #expect(exact.first?.ident == "XPRU")
        #expect(exact.first?.kind == .airport)
        // Código IATA.
        #expect(try index.search("pru").first?.ident == "XPRU")
        // Prefijo: PRV (VOR), PRN (NDB), PRD (DME).
        let prefix = try index.search("PR")
        #expect(Set(prefix.map(\.ident)).isSuperset(of: ["PRV", "PRN", "PRD"]))
    }

    @Test func buscaPorNombreSinAcentos() throws {
        let (index, _) = try buildFixtureIndex()
        // "Base de Hidroaviones de Prueba"
        let byName = try index.search("hidroaviones")
        #expect(byName.map(\.ident) == ["XAGU"])
        // Ciudad, sin importar mayúsculas.
        #expect(try index.search("ciudad prueba").first?.ident == "XPRU")
        // Varias palabras: todas tienen que estar.
        #expect(try index.search("helipuerto prueba").map(\.ident) == ["XHEL"])
        #expect(try index.search("zzzz").isEmpty)
    }

    @Test func puntosPorZona() throws {
        let (index, _) = try buildFixtureIndex()
        let box = GeoBox(minLatitude: -35, maxLatitude: -34, minLongitude: -59, maxLongitude: -58)
        let airports = try index.points(in: box, kinds: [.airport])
        #expect(Set(airports.map(\.ident)) == ["XPRU", "XHEL", "XAGU"])
        // El de pista pavimentada más larga va primero.
        #expect(airports.first?.ident == "XPRU")
        let navaids = try index.points(in: box, kinds: [.vor, .ndb, .dme])
        #expect(Set(navaids.map(\.ident)) == ["PRV", "PRN", "PRD"])
        let vor = try #require(navaids.first { $0.ident == "PRV" })
        #expect(vor.detail == "115.30")
        // Los puntos en ruta que usan aerovías tienen más rango.
        let fixes = try index.points(in: GeoBox(minLatitude: -40, maxLatitude: -30, minLongitude: -65, maxLongitude: -55), kinds: [.fix], minRank: 10)
        #expect(Set(fixes.map(\.ident)) == ["ALFAA", "BRAVO", "CHARL"])
        // Fuera de la zona no aparece nada.
        let empty = try index.points(in: GeoBox(minLatitude: 10, maxLatitude: 20, minLongitude: 10, maxLongitude: 20), kinds: Set(NavPoint.Kind.allCases))
        #expect(empty.isEmpty)
    }

    @Test func aerovíasPorZona() throws {
        let (index, _) = try buildFixtureIndex()
        let box = GeoBox(minLatitude: -34, maxLatitude: -32, minLongitude: -62, maxLongitude: -60)
        let lines = try index.airways(in: box)
        #expect(lines.count == 2)
        let high = try index.airways(in: box, high: true)
        #expect(high.map(\.names) == [["UW10", "UL780"]])
        #expect(high.first?.baseFL == 245)
        #expect(high.first?.topFL == 460)
    }

    @Test func aeropuertoCompleto() throws {
        let (index, _) = try buildFixtureIndex()
        let apt = try #require(try index.airport("xpru"))
        #expect(apt.name == "Aeropuerto de Prueba")
        #expect(apt.iata == "PRU")
        #expect(apt.transitionAltitudeFt == 3000)
        #expect(apt.runways.map(\.name) == ["13/31"])
        #expect(apt.runways.first?.ends.first?.displacedThresholdM == 100)
        #expect(apt.ramps.map(\.name) == ["1A", "Puesto aviación general"])
        #expect(apt.ramps.first?.aircraftTypes == ["heavy", "jets"])
        #expect(apt.frequencies.count == 4)
        #expect(apt.datum == Coordinate(latitude: -34.56, longitude: -58.415))
        #expect(try index.airport("NOEX") == nil)
    }

    @Test func cajaQueCruzaElAntimeridiano() {
        let box = GeoBox(center: Coordinate(latitude: 0, longitude: 179), latitudeDelta: 10, longitudeDelta: 10)
        #expect(box.minLongitude == 174)
        #expect(box.maxLongitude == -176)
        #expect(box.parts.count == 2)
    }

    @Test func detectaSiEstaAlDia() throws {
        let fixtures = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
        let root = fixtures.appendingPathComponent("XPlane", isDirectory: true)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("navindex-\(UUID().uuidString)/i.sqlite")
        #expect(!NavIndex.isUpToDate(at: url, xplaneRoot: root))
        try NavIndex.build(xplaneRoot: root, to: url)
        #expect(NavIndex.isUpToDate(at: url, xplaneRoot: root))
    }

    @Test func ordenaPorImportanciaYDistancia() throws {
        let (index, _) = try buildFixtureIndex()
        // Por nombre, el aeropuerto con pista pavimentada larga va antes que el helipuerto.
        #expect(try index.search("prueba").first?.ident == "XPRU")
        func p(_ ident: String, rank: Int, lat: Double, lon: Double) -> NavPoint {
            NavPoint(id: 0, kind: .airport, ident: ident, name: "", region: "", coordinate: Coordinate(latitude: lat, longitude: lon), detail: nil, rank: rank)
        }
        let aqui = Coordinate(latitude: -33, longitude: -61)
        let grandeCerca = p("SACO", rank: 3_200, lat: -31.3, lon: -64.2)
        let chicoCerca = p("SACD", rank: 1_000, lat: -33.2, lon: -60.9)
        let lejos = p("LEBA", rank: 1_380, lat: 37.8, lon: -4.8)
        let orden = [chicoCerca, lejos, grandeCerca].sorted {
            NavIndex.relevance($0, near: aqui) > NavIndex.relevance($1, near: aqui)
        }
        #expect(orden.map(\.ident) == ["SACO", "SACD", "LEBA"])
    }

    @Test func palabrasDeBusqueda() {
        #expect(NavIndex.searchTokens("Córdoba, Ing. Taravella") == ["cordoba", "ing", "taravella"])
    }
}

@Suite("Aerovías unidas para el mapa")
struct AirwayChainTests {
    func tramo(_ id: Int, _ a: (Double, Double), _ b: (Double, Double), alta: Bool = true) -> AirwayLine {
        AirwayLine(id: id, names: ["UA\(id)"], from: "A\(id)", to: "B\(id)",
                   fromCoordinate: Coordinate(latitude: a.0, longitude: a.1), toCoordinate: Coordinate(latitude: b.0, longitude: b.1),
                   isHigh: alta, baseFL: 245, topFL: 460)
    }

    @Test func uneTramosSeguidos() {
        // Una línea de 4 tramos (cargados desordenados y dados vuelta) y un cruce en (0, 2).
        let tramos = [
            tramo(1, (0, 2), (0, 1)), tramo(2, (0, 0), (0, 1)), tramo(3, (0, 2), (0, 3)), tramo(4, (0, 3), (0, 4)),
            tramo(5, (1, 2), (0, 2)),
            tramo(6, (5, 5), (5, 6), alta: false),
        ]
        let cadenas = AirwayChains.stitch(tramos)
        // Cada tramo aparece una sola vez: puntos - 1 por cadena suma los 6 tramos.
        #expect(cadenas.reduce(0) { $0 + $1.coordinates.count - 1 } == 6)
        #expect(cadenas.count <= 3)
        #expect(cadenas.filter { !$0.isHigh }.count == 1)
        #expect(Set(cadenas.map(\.id)).count == cadenas.count)
    }

    @Test func cierraLosCiclos() {
        let cuadrado = [tramo(1, (0, 0), (0, 1)), tramo(2, (0, 1), (1, 1)), tramo(3, (1, 1), (1, 0)), tramo(4, (1, 0), (0, 0))]
        let cadenas = AirwayChains.stitch(cuadrado)
        #expect(cadenas.count == 1)
        #expect(cadenas[0].coordinates.count == 5)
        #expect(cadenas[0].coordinates.first == cadenas[0].coordinates.last)
    }
}
