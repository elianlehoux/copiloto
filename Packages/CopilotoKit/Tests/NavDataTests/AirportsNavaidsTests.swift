import Foundation
import Testing
@testable import NavData

func aptFixture() throws -> URL {
    try fixtureRoot()
        .appendingPathComponent("Global Scenery/Global Airports/Earth nav data/apt.dat")
}

@Suite("earth_nav.dat")
struct NavaidTests {
    @Test func leeRadioayudasYDescartaLineasMalas() throws {
        let result = try NavaidParser.parse(contentsOf: fixtureFile("earth_nav.dat"))
        #expect(result.header?.cycle == "2401")
        // 7 válidas, 3 descartadas: FPAP (14, no se usa), latitud imposible y texto suelto.
        #expect(result.items.count == 7)
        #expect(result.skippedCount == 3)
        #expect(result.items.map(\.kind) == [.ndb, .vor, .localizer, .glideslope, .outerMarker, .dme, .dmeStandalone])
    }

    @Test func entiendeVOR() throws {
        let result = try NavaidParser.parse(contentsOf: fixtureFile("earth_nav.dat"))
        let vor = try #require(result.items.first { $0.kind == .vor })
        #expect(vor.ident == "PRV")
        #expect(vor.frequencyText == "115.30")
        #expect(vor.rangeNm == 130)
        #expect(vor.extra == -8)
        #expect(vor.terminalArea == nil)
        #expect(vor.region == "SA")
        #expect(vor.name == "PRUEBA VOR/DME")
        #expect(vor.hasDME)
        #expect(vor.kind.isMapPoint)
    }

    @Test func entiendeNDBYLocalizador() throws {
        let result = try NavaidParser.parse(contentsOf: fixtureFile("earth_nav.dat"))
        let ndb = try #require(result.items.first { $0.kind == .ndb })
        #expect(ndb.frequencyText == "320")
        let loc = try #require(result.items.first { $0.kind == .localizer })
        #expect(loc.ident == "IPR")
        #expect(loc.terminalArea == "SABE")
        #expect(loc.runway == "13")
        #expect(loc.name == "ILS-cat-I")
        #expect(loc.localizerCourseTrue == 117)
        #expect(!loc.kind.isMapPoint)
    }
}

@Suite("apt.dat")
struct AirportTests {
    @Test func leeLosTresAeropuertos() throws {
        let result = try AirportParser.parse(contentsOf: aptFixture())
        #expect(result.header?.version == 1200)
        #expect(result.airports.map(\.ident) == ["XPRU", "XHEL", "XAGU"])
        #expect(result.airports.map(\.kind) == [.land, .heliport, .seaplaneBase])
        // Solo la pista rota se descarta: rodajes y señales se ignoran sin contarlas.
        #expect(result.skippedCount == 1)
        #expect(result.skippedLines == [15])
    }

    @Test func datosGenerales() throws {
        let apt = try #require(try AirportParser.parse(contentsOf: aptFixture()).airports.first)
        #expect(apt.name == "Aeropuerto de Prueba")
        #expect(apt.elevationFt == 20)
        #expect(apt.icao == "XPRU")
        #expect(apt.iata == "PRU")
        #expect(apt.city == "Ciudad Prueba")
        #expect(apt.country == "ARG Argentina")
        #expect(apt.region == "SA")
        #expect(apt.transitionAltitudeFt == 3000)
        #expect(apt.transitionLevelFt == 4000)
        #expect(apt.datum == Coordinate(latitude: -34.56, longitude: -58.415))
        #expect(apt.coordinate == apt.datum)
    }

    @Test func pistas() throws {
        let apt = try #require(try AirportParser.parse(contentsOf: aptFixture()).airports.first)
        #expect(apt.runways.count == 1)
        let rwy = try #require(apt.runways.first)
        #expect(rwy.name == "13/31")
        #expect(rwy.widthM == 45)
        #expect(rwy.isPaved)
        #expect(rwy.ends[0].displacedThresholdM == 100)
        #expect(rwy.ends[1].overrunM == 60)
        // Unos 2.340 m entre cabeceras.
        #expect(abs(rwy.lengthM - 2_340) < 5)
        #expect(apt.hasPavedRunway)
    }

    @Test func puestosYFrecuencias() throws {
        let apt = try #require(try AirportParser.parse(contentsOf: aptFixture()).airports.first)
        #expect(apt.ramps.map(\.name) == ["1A", "Puesto aviación general"])
        #expect(apt.ramps[0].acceptsJets)
        #expect(!apt.ramps[1].acceptsJets)
        #expect(apt.ramps[0].type == "gate")
        #expect(apt.frequencies.map(\.kind) == [.atis, .ground, .tower, .approach])
        #expect(apt.frequencies[2].mhzText == "118.850")
        #expect(apt.frequencies[2].name == "Torre Prueba")
    }

    @Test func helipuertoEHidroaviones() throws {
        let airports = try AirportParser.parse(contentsOf: aptFixture()).airports
        let heli = airports[1]
        #expect(heli.helipadCount == 1)
        #expect(heli.runways.isEmpty)
        // Sin punto de referencia ni pistas: se ubica en el primer puesto.
        #expect(heli.coordinate == Coordinate(latitude: -34.6001, longitude: -58.4001))
        let agua = airports[2]
        #expect(agua.runways.first?.isWater == true)
        #expect(agua.runways.first?.name == "08/26")
        // Frecuencia en el formato viejo (decenas de kHz).
        #expect(agua.frequencies.first?.kind == .unicom)
        #expect(agua.frequencies.first?.kHz == 123_000)
        // Sin punto de referencia: el centro de la pista.
        let c = try #require(agua.coordinate)
        #expect(abs(c.longitude - -58.29) < 0.0001)
    }

    @Test func toleraFinDeLineaDeWindows() throws {
        let text = "I\r\n1200 Version\r\n\r\n1 10 0 0 XWIN Ventanas\r\n1302 icao_code XWIN\r\n99\r\n"
        let result = AirportParser.parse(Data(text.utf8))
        #expect(result.airports.count == 1)
        #expect(result.airports[0].name == "Ventanas")
        #expect(result.airports[0].icao == "XWIN")
    }

    @Test func puestoSinNombre() throws {
        let text = "I\n1200 Version\n\n1 10 0 0 XSIN Sin nombre\n1300 -34.5 -58.4 90.0 tie_down props \n99\n"
        let result = AirportParser.parse(Data(text.utf8))
        #expect(result.skippedCount == 0)
        #expect(result.airports[0].ramps.first?.name == "")
    }

    @Test func distanciaGeodesica() {
        // Aeroparque a Córdoba: unos 350 NM.
        let d = Geo.distanceNm(
            Coordinate(latitude: -34.5592, longitude: -58.4156),
            Coordinate(latitude: -31.3236, longitude: -64.2080)
        )
        #expect(abs(d - 348) < 5)
    }
}

@Suite("earth_mora.dat")
struct MoraTests {
    // Datos inventados: dos filas de 30 cuadros, la segunda cruza el antimeridiano.
    let texto = """
    I
    1150 Version - inventado para pruebas

    -33 -070 \((0..<30).map { $0 == 1 ? "200" : "045" }.joined(separator: " "))
    -34 170 \((0..<30).map { $0 == 12 ? "010" : "000" }.joined(separator: " "))
    99
    """

    @Test func esquinaSuroeste() {
        let g = MoraParser.parse(Data(texto.utf8))
        // -33 -069 → cuadro de 33°S a 32°S y de 69°W a 68°W.
        #expect(g.feet(at: Coordinate(latitude: -32.5, longitude: -68.5)) == 20_000)
        #expect(g.feet(at: Coordinate(latitude: -32.5, longitude: -69.5)) == 4_500)
        #expect(g.feet(at: Coordinate(latitude: -33.5, longitude: -68.5)) == nil)
        // 170 + 12 = 182 → -178; los ceros no se guardan.
        #expect(g.feet(at: Coordinate(latitude: -33.5, longitude: -177.5)) == 1_000)
        #expect(g.count == 31)
    }

    @Test func perfilALoLargoDeLaRuta() throws {
        let g = MoraParser.parse(Data(texto.utf8))
        let ruta = [Coordinate(latitude: -32.5, longitude: -69.9), Coordinate(latitude: -32.5, longitude: -67.1)]
        let p = g.profile(along: ruta, stepNm: 5)
        #expect(p.first?.distanceNm == 0)
        #expect(p.map(\.distanceNm) == p.map(\.distanceNm).sorted())
        #expect(p.map(\.feet).max() == 20_000)
        #expect(p.first?.feet == 4_500 && p.last?.feet == 4_500)
        #expect(try #require(p.last?.distanceNm) > 140)
    }
}
