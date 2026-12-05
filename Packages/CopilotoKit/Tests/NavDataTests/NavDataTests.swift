import Foundation
import Testing
@testable import NavData

/// Carpeta falsa de X-Plane con datos inventados, dentro de los recursos de las pruebas.
func fixtureRoot() throws -> URL {
    let url = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
    return url.appendingPathComponent("XPlane", isDirectory: true)
}

func fixtureFile(_ name: String) throws -> URL {
    try fixtureRoot()
        .appendingPathComponent("Resources", isDirectory: true)
        .appendingPathComponent("default data", isDirectory: true)
        .appendingPathComponent(name)
}

@Suite("Encabezado de archivos")
struct HeaderTests {
    @Test func leeVersionCicloYBuild() throws {
        let header = try #require(FileHeader.parse(versionLine: "1200 Version - data cycle 2401, build 20231229, metadata FixXP1200. Copyright"))
        #expect(header.version == 1200)
        #expect(header.cycle == "2401")
        #expect(header.build == "20231229")
    }

    @Test func toleraFormatoViejoSinEspacio() throws {
        let header = try #require(FileHeader.parse(versionLine: "1101 Version -data cycle 1602, build 20160204, metadata FixXP1100."))
        #expect(header.version == 1101)
        #expect(header.cycle == "1602")
    }

    @Test func rechazaLineaSinVersion() {
        #expect(FileHeader.parse(versionLine: "Copyright sin número") == nil)
    }
}

@Suite("earth_fix.dat")
struct FixTests {
    @Test func leePuntosYDescartaLineasMalas() throws {
        let result = try FixParser.parse(contentsOf: fixtureFile("earth_fix.dat"))
        #expect(result.header?.cycle == "2401")
        #expect(result.items.count == 5)
        #expect(result.skippedCount == 2)
        #expect(result.skippedLines == [9, 10])
    }

    @Test func distingueEnRutaYTerminal() throws {
        let fixes = try FixParser.parse(contentsOf: fixtureFile("earth_fix.dat")).items
        let alfa = try #require(fixes.first { $0.ident == "ALFAA" })
        #expect(alfa.isEnroute)
        #expect(alfa.region == "SA")
        #expect(alfa.coordinate == Coordinate(latitude: -34.5, longitude: -58.5))

        let rio = try #require(fixes.first { $0.ident == "RIO01" })
        #expect(rio.terminalArea == "SABE")
        #expect(!rio.isEnroute)
    }

    @Test func nombreConEspacios() throws {
        let fixes = try FixParser.parse(contentsOf: fixtureFile("earth_fix.dat")).items
        let vfr = try #require(fixes.first { $0.ident == "VFRSI" })
        #expect(vfr.name == "SAN ISIDRO PUENTE")
    }

    @Test func tipoARINCDesempaquetado() throws {
        let fixes = try FixParser.parse(contentsOf: fixtureFile("earth_fix.dat")).items
        #expect(fixes.first { $0.ident == "ALFAA" }?.arincType == "V  ")
        #expect(fixes.first { $0.ident == "BRAVO" }?.arincType == "W E")
    }

    @Test func formatoViejoSinNombre() throws {
        let fix = try #require(FixParser.parseLine("37.770908333 -122.082811111  AAAME ENRT K2 4530263"))
        #expect(fix.name == "AAAME")
    }
}

@Suite("earth_awy.dat")
struct AirwayTests {
    @Test func leeTramosConFinDeLineaWindows() throws {
        let result = try AirwayParser.parse(contentsOf: fixtureFile("earth_awy.dat"))
        #expect(result.header?.version == 1100)
        #expect(result.items.count == 3)
        #expect(result.skippedCount == 1)
    }

    @Test func camposDeUnTramo() throws {
        let segments = try AirwayParser.parse(contentsOf: fixtureFile("earth_awy.dat")).items
        let first = segments[0]
        #expect(first.from == AirwayPoint(ident: "ALFAA", region: "SA", kind: .fix))
        #expect(first.to.ident == "BRAVO")
        #expect(first.direction == .both)
        #expect(first.level == .high)
        #expect(first.baseHundredsFt == 245)
        #expect(first.topHundredsFt == 460)
        #expect(first.names == ["UW10", "UL780"])

        #expect(segments[1].direction == .forward)
        #expect(segments[2].to.kind == .vhf)
        #expect(segments[2].direction == .backward)
    }
}

@Suite("CIFP")
struct CIFPTests {
    func sabe() throws -> AirportProcedures {
        try CIFPParser.parse(contentsOf: fixtureFile("CIFP/SABE.dat"))
    }

    @Test func cuentaProcedimientosYPistas() throws {
        let airport = try sabe()
        #expect(airport.icao == "SABE")
        #expect(airport.sids.map(\.ident) == ["PRUE1A"])
        #expect(airport.stars.map(\.ident) == ["PRUE1B"])
        #expect(airport.approaches.map(\.ident) == ["R13"])
        #expect(airport.runways.map(\.ident) == ["RW13", "RW31"])
        #expect(airport.skippedCount == 1)
        // La altitud de transición viene en cada tramo (03000).
        #expect(airport.transitionAltitudeFt == 3_000)
        #expect(airport.sids[0].legs[0].transitionAltitudeFt == 3_000)
    }

    @Test func tramosDeLaSalida() throws {
        let sid = try #require(try sabe().sids.first)
        #expect(sid.legs.count == 3)
        #expect(sid.runwayTransitions == ["RW13", "ALL"])

        let first = sid.legs[0]
        #expect(first.pathTerminator == "VA")
        #expect(first.fix == nil)
        #expect(first.magneticCourse == 130)
        #expect(first.altitude == .atOrAbove(.feet(500)))

        let second = sid.legs[1]
        #expect(second.fix == "ALFAA")
        #expect(second.turnDirection == "L")
        #expect(second.speedLimit == 250)

        #expect(sid.legs[2].altitude == .at(.flightLevel(100)))
        #expect(sid.legs[2].routeType == "6")
    }

    @Test func restriccionEntreDosAlturas() throws {
        let star = try #require(try sabe().stars.first)
        #expect(star.legs[0].altitude == .between(lower: .flightLevel(100), upper: .flightLevel(150)))
        #expect(star.legs[1].altitude == .atOrBelow(.feet(6000)))
        #expect(star.legs[1].speedLimit == 210)
    }

    @Test func anguloDeDescensoDeLaAproximacion() throws {
        let approach = try #require(try sabe().approaches.first)
        #expect(approach.transitions == ["RIO01", ""])
        #expect(approach.legs[1].verticalAngle == -3)
        #expect(approach.legs[1].waypointDescription == "E  F")
    }

    @Test func umbralDePista() throws {
        let runway = try #require(try sabe().runways.first)
        #expect(runway.number == "13")
        #expect(runway.thresholdElevationFt == 18)
        #expect(runway.landingSystemIdent == "IAEP")
        let threshold = try #require(runway.threshold)
        #expect(abs(threshold.latitude - -34.5590556) < 0.00001)
        #expect(abs(threshold.longitude - -58.4147500) < 0.00001)
    }

    @Test func alturas() {
        #expect(Altitude.parse("FL180") == .flightLevel(180))
        #expect(Altitude.parse("04000") == .feet(4000))
        #expect(Altitude.parse("") == nil)
        #expect(Altitude.flightLevel(180).feet == 18000)
    }
}

@Suite("Ubicar datos y prueba completa")
struct LocatorTests {
    @Test func usaDefaultDataSiNoHayCustomData() throws {
        let source = try NavDataLocator.locate(xplaneRoot: fixtureRoot())
        #expect(source.origin == .defaultData)
    }

    @Test func prefiereCustomData() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let custom = root.appendingPathComponent("Custom Data", isDirectory: true)
        try FileManager.default.createDirectory(at: custom, withIntermediateDirectories: true)
        try Data("I\n1200 Version - data cycle 2513\n99\n".utf8).write(to: custom.appendingPathComponent("earth_fix.dat"))
        try Data("AIRAC cycle    : 2513\nVersion        : 1\n".utf8).write(to: custom.appendingPathComponent("cycle_info.txt"))

        let source = try NavDataLocator.locate(xplaneRoot: root)
        #expect(source.origin == .custom)
        #expect(NavDataLocator.cycleFromCycleInfo(in: source.folder) == "2513")
    }

    @Test func avisaSiNoEsXPlane() {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        #expect(throws: NavDataLocatorError.notAnXPlaneFolder(root.path)) {
            try NavDataLocator.locate(xplaneRoot: root)
        }
    }

    @Test func pruebaCompletaDeLaFase0() throws {
        let report = try NavDataProbe.run(xplaneRoot: fixtureRoot(), airport: "SABE")
        #expect(report.cycle == "2401")
        #expect(report.fixes.count == 5)
        #expect(report.enrouteFixCount == 4)
        #expect(report.airwaySegments.count == 3)
        #expect(report.airwayCount == 4)
        #expect(report.cifpAirportCount == 1)
        #expect(report.airport?.sids.count == 1)
    }
}
