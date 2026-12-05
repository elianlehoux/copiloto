import Foundation
import Testing
import NavData
import NavIndex
@testable import RouteEngine

/// Arma el índice, el grafo y el planificador con la red inventada de XORI a XDES.
func makePlanner() throws -> (RoutePlanner, AirwayGraph) {
    let fixtures = try #require(Bundle.module.url(forResource: "Fixtures", withExtension: nil))
    let root = fixtures.appendingPathComponent("XPlane", isDirectory: true)
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("rutas-\(UUID().uuidString)", isDirectory: true)
        .appendingPathComponent("indice.sqlite")
    try NavIndex.build(xplaneRoot: root, to: url)
    let index = try NavIndex(url: url)
    let graph = try AirwayGraph.load(from: index)
    let source = try NavDataLocator.locate(xplaneRoot: root)
    return (RoutePlanner(index: index, graph: graph, source: source), graph)
}

@Suite("Motor de rutas")
struct RouteEngineTests {
    @Test func grafoRespetaElSentido() throws {
        let (_, graph) = try makePlanner()
        #expect(graph.nodes.count == 7)  // A, B, C, D, E, F y el VOR VVV
        let a = try #require(graph.node(ident: "AAAAA", region: "SA"))
        let d = try #require(graph.node(ident: "DDDDD", region: "SA"))
        // UM9 es de un solo sentido: de DDDDD a AAAAA sí, al revés no.
        let um9 = graph.airwayNames.firstIndex(of: "UM9").map(Int32.init)
        #expect(graph.edges[d].contains { Int($0.to) == a && $0.airways.contains(um9!) })
        #expect(!graph.edges[a].contains { Int($0.to) == d })
        // El VOR sirve de nodo para W3.
        #expect(graph.node(ident: "VVV", region: "SA") != nil)
    }

    @Test func nodosCercanos() throws {
        let (_, graph) = try makePlanner()
        let near = graph.nodes(near: Coordinate(latitude: -34, longitude: -58), radiusNm: 60)
        #expect(near.map { graph.nodes[$0.index].ident } == ["AAAAA"])
        #expect(near[0].distanceNm > 25 && near[0].distanceNm < 40)
    }

    @Test func rutaMasCortaConSalidaYLlegada() throws {
        let (planner, _) = try makePlanner()
        let options = try planner.routes(RouteRequest(origin: "xori", destination: "XDES", cruiseFL: 350))
        let best = try #require(options.first)
        #expect(best.routeString == "ORI1A AAAAA UA1 DDDDD DES1A")
        #expect(best.sid?.ident == "ORI1A")
        #expect(best.sid?.runways == ["13"])
        #expect(best.star?.ident == "DES1A")
        #expect(best.airways == ["UA1"])
        #expect(best.airwayChanges == 0)
        #expect(best.waypoints.map(\.ident) == ["XORI", "AAAAA", "BBBBB", "CCCCC", "DDDDD", "XDES"])
        // La distancia directa es de unos 343 NM; por aerovías tiene que ser un poco más.
        #expect(best.distanceNm > 343 && best.distanceNm < 380)
        // Nunca usa UM9 en este sentido.
        #expect(!options.contains { $0.airways.contains("UM9") })
    }

    @Test func alternativasDistintas() throws {
        let (planner, _) = try makePlanner()
        let options = try planner.routes(RouteRequest(origin: "XORI", destination: "XDES", alternatives: 3))
        #expect(options.count >= 2)
        #expect(Set(options.map(\.routeString)).count == options.count)
        // Alguna alternativa va por UB2 (el camino del sur).
        #expect(options.dropFirst().contains { $0.airways.contains("UB2") })
    }

    @Test func nivelBajoPrefiereAeroviasBajas() throws {
        let (planner, _) = try makePlanner()
        // A FL150 conviene W3 (baja) entre BBBBB y CCCCC aunque haya que cambiar de aerovía.
        let options = try planner.routes(RouteRequest(origin: "XORI", destination: "XDES", departureRunway: "13", cruiseFL: 150, alternatives: 1))
        #expect(options.first?.routeString == "ORI1A AAAAA UA1 BBBBB W3 CCCCC UA1 DDDDD DES1A")
        #expect(options.first?.airwayChanges == 2)
        // Sin pista elegida, la salida por KKKKK evita además el tramo alto AAAAA–BBBBB.
        let any = try planner.routes(RouteRequest(origin: "XORI", destination: "XDES", cruiseFL: 150, alternatives: 1))
        #expect(any.first?.routeString == "ORI3C KKKKK DCT BBBBB W3 CCCCC UA1 DDDDD DES1A")
    }

    @Test func pistaElegidaYSalidaFueraDeAerovia() throws {
        let (planner, _) = try makePlanner()
        // Por la 31 solo está ORI3C, que termina en KKKKK, un punto que no está en ninguna aerovía.
        let options = try planner.routes(RouteRequest(origin: "XORI", destination: "XDES", departureRunway: "31", alternatives: 1))
        let best = try #require(options.first)
        #expect(best.routeString == "ORI3C KKKKK DCT BBBBB UA1 DDDDD DES1A")
        #expect(best.steps.first?.airway == nil)
    }

    @Test func sinProcedimientosVaDirectoALaRed() throws {
        let (planner, _) = try makePlanner()
        // XDES no tiene salidas ni XORI llegadas: entra y sale de la red por el punto más cercano.
        // De vuelta sí puede usar UM9, que es recta.
        let options = try planner.routes(RouteRequest(origin: "XDES", destination: "XORI", alternatives: 1))
        let best = try #require(options.first)
        #expect(best.routeString == "DDDDD UM9 AAAAA")
        #expect(best.sid == nil && best.star == nil)
    }

    @Test func aeropuertoDesconocido() throws {
        let (planner, _) = try makePlanner()
        #expect(throws: RouteError.unknownAirport("ZZZZ")) {
            try planner.routes(RouteRequest(origin: "ZZZZ", destination: "XDES"))
        }
    }

    @Test func procedimientoPorPista() {
        func leg(_ t: String, _ fix: String) -> ProcedureLeg {
            ProcedureLeg(sequence: 10, routeType: "5", transition: t, fix: fix, fixRegion: "SA", pathTerminator: "TF", waypointDescription: "E", turnDirection: nil, recommendedNavaid: nil, magneticCourse: nil, distanceOrTime: nil, altitude: nil, speedLimit: nil, verticalAngle: nil)
        }
        let both = Procedure(kind: .sid, ident: "X1A", legs: [leg("RW13B", "AAAAA")])
        #expect(RoutePlanner.serves(both, runway: "13L"))
        #expect(RoutePlanner.serves(both, runway: "13R"))
        #expect(!RoutePlanner.serves(both, runway: "31L"))
        let any = Procedure(kind: .star, ident: "X1B", legs: [leg("ALL", "AAAAA")])
        #expect(RoutePlanner.serves(any, runway: "31"))
    }
}

@Suite("Archivo .fms")
struct FMSFileTests {
    @Test func exportaYReleeIgual() throws {
        let (planner, graph) = try makePlanner()
        let route = try #require(try planner.routes(RouteRequest(origin: "XORI", destination: "XDES", alternatives: 1)).first)
        let file = FMSFile.make(route: route, cycle: "2401", departureRunway: "13", arrivalRunway: "36", approach: "I36",
                                originElevationFt: 50, destinationElevationFt: 1_600) { wp in
            wp.ident == "VVV" ? 3 : 11
        }
        _ = graph
        let text = file.text
        #expect(text.hasPrefix("I\n1100 Version\nCYCLE 2401\nADEP XORI\nDEPRWY RW13\nSID ORI1A\nADES XDES\nDESRWY RW36\nSTAR DES1A\nAPP I36\nNUMENR 6\n"))
        #expect(text.contains("1 XORI ADEP 50.000000 -34.000000 -58.000000\n"))
        #expect(text.contains("11 AAAAA DRCT 0.000000"))
        #expect(text.contains("11 BBBBB UA1 0.000000"))
        #expect(text.contains("11 DDDDD UA1 0.000000"))
        #expect(text.hasSuffix("1 XDES ADES 1600.000000 -31.000000 -64.000000\n"))
        #expect(file.name == "XORIXDES")
        // Releído da lo mismo.
        let again = try FMSFile.parse(text)
        #expect(again == file)
    }

    @Test func sinPistaNoPoneProcedimientos() {
        let file = FMSFile(cycle: "2401", departure: "XORI", sid: "ORI1A", destination: "XDES", star: "DES1A", approach: "I36",
                           waypoints: [])
        #expect(!file.text.contains("SID"))
        #expect(!file.text.contains("STAR"))
        #expect(!file.text.contains("APP"))
        #expect(throws: FMSFile.ParseError.notFMS) { try FMSFile.parse("hola") }
    }
}
