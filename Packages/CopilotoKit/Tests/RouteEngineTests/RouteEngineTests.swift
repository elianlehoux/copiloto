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

    @Test func pasaPorPuntosIntermedios() throws {
        let (planner, _) = try makePlanner()
        let options = try planner.routes(RouteRequest(origin: "XORI", destination: "XDES", via: ["vvv"]))
        #expect(!options.isEmpty)
        for o in options {
            #expect(o.waypoints.map(\.ident).contains("VVV"))
            #expect(o.waypoints.first?.ident == "XORI")
            #expect(o.waypoints.last?.ident == "XDES")
            #expect(o.waypoints.filter { $0.ident == "XDES" }.count == 1)
        }
        // La opción todo directo siempre está.
        #expect(options.contains { $0.routeString == "VVV" })
        #expect(throws: RouteError.unknownPoint("NOEXI")) {
            try planner.routes(RouteRequest(origin: "XORI", destination: "XDES", via: ["NOEXI"]))
        }
    }

    @Test func rutaManualDirectaYTramos() throws {
        let (planner, _) = try makePlanner()
        let manual = try #require(try planner.routes(RouteRequest(origin: "XORI", destination: "XDES", via: ["VVV"], directOnly: true)).first)
        #expect(manual.sid == nil && manual.star == nil)
        #expect(manual.waypoints.map(\.ident) == ["XORI", "VVV", "XDES"])
        #expect(manual.legs.count == 2)
        #expect(manual.legs.allSatisfy { $0.via == nil })
        #expect(abs((manual.legs.last?.cumulativeNm ?? 0) - manual.distanceNm) < 0.01)
        let sinPuntos = try #require(try planner.routes(RouteRequest(origin: "XORI", destination: "XDES", directOnly: true)).first)
        #expect(sinPuntos.legs.count == 1)
        #expect(sinPuntos.routeString == "DCT")
    }

    @Test func tramosDeRutaPorAerovias() throws {
        let (planner, _) = try makePlanner()
        let r = try #require(try planner.routes(RouteRequest(origin: "XORI", destination: "XDES", alternatives: 1)).first)
        let legs = r.legs
        #expect(legs.first?.from.ident == "XORI")
        #expect(legs.last?.to.ident == "XDES")
        #expect(legs.contains { $0.via == "UA1" })
        #expect(abs((legs.last?.cumulativeNm ?? 0) - r.distanceNm) < 0.5)
        #expect(legs.allSatisfy { $0.trueCourse >= 0 && $0.trueCourse < 360 })
    }

    @Test func puntosPropiosPorCoordenadas() throws {
        let a = try #require(UserWaypoint.parse("3235S06011W"))
        #expect(abs(a.coordinate.latitude - -32.5833) < 0.001)
        #expect(abs(a.coordinate.longitude - -60.1833) < 0.001)
        #expect(a.region == UserWaypoint.region)
        let b = try #require(UserWaypoint.parse("-32.5833, -60.1833"))
        #expect(b.ident == "3235S06011W")
        #expect(UserWaypoint.parse("VIC") == nil)
        #expect(UserWaypoint.parse("ESKAD") == nil)
        #expect(UserWaypoint.ident(for: Coordinate(latitude: 34.5, longitude: 58.25)) == "3430N05815E")

        let (planner, _) = try makePlanner()
        let r = try #require(try planner.routes(RouteRequest(origin: "XORI", destination: "XDES", via: ["3330S05900W"], directOnly: true)).first)
        #expect(r.waypoints.map(\.ident) == ["XORI", "3330S05900W", "XDES"])
        let fms = FMSFile.make(route: r, cycle: "2401", departureRunway: nil, arrivalRunway: nil, approach: nil,
                               originElevationFt: 0, destinationElevationFt: 0) { _ in 11 }
        #expect(fms.text.contains("28 3330S05900W DRCT"))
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

@Suite("Salidas y llegadas punto por punto")
struct ProcedurePathTests {
    func leg(_ type: String, _ t: String, _ fix: String?, _ alt: AltitudeConstraint? = nil, _ speed: Int? = nil) -> ProcedureLeg {
        ProcedureLeg(sequence: 10, routeType: type, transition: t, fix: fix, fixRegion: "SA", pathTerminator: "TF", waypointDescription: "E", turnDirection: nil, recommendedNavaid: nil, magneticCourse: nil, distanceOrTime: nil, altitude: alt, speedLimit: speed, verticalAngle: nil)
    }

    @Test func rutaConPuntosDeSalidaYLlegada() throws {
        let (planner, _) = try makePlanner()
        let best = try #require(try planner.routes(RouteRequest(origin: "XORI", destination: "XDES", alternatives: 1)).first)
        #expect(best.departurePoints.map(\.ident) == ["AAAAA"])
        #expect(best.departurePoints.first?.restriction?.lowerFt == 3_000)
        #expect(best.arrivalPoints.map(\.ident) == ["DDDDD", "DES01"])
        #expect(best.arrivalPoints.first?.restriction?.text == "entre FL100 y FL150")
        #expect(best.arrivalPoints.last?.restriction?.upperFt == 6_000)
        #expect(best.fullPath.map(\.ident) == ["XORI", "AAAAA", "BBBBB", "CCCCC", "DDDDD", "DES01", "XDES"])
        // El punto de empalme conserva la restricción aunque lo nombre la aerovía.
        #expect(best.fullPath[4].restriction != nil)
        // El .fms sigue llevando solo la parte en ruta.
        #expect(best.waypoints.map(\.ident) == ["XORI", "AAAAA", "BBBBB", "CCCCC", "DDDDD", "XDES"])
    }

    @Test func ordenDeLosTramos() {
        // Llegada: transición en ruta → común → pista, aunque el archivo venga en otro orden.
        let star = Procedure(kind: .star, ident: "X1A", legs: [
            leg("6", "RW13B", "PISTA"), leg("5", "", "COMUN"), leg("4", "TRANS", "ENTRA"), leg("4", "OTRA", "NOVA"), leg("6", "RW31", "NOVA2"),
        ])
        #expect(ProcedurePath.legs(of: star, runway: "13L", transition: "TRANS").compactMap(\.fix) == ["ENTRA", "COMUN", "PISTA"])
        // Salida: pista → común → transición.
        let sid = Procedure(kind: .sid, ident: "X1B", legs: [
            leg("1", "RW13", nil), leg("1", "RW13", "UNO"), leg("1", "RW31", "TRES"), leg("3", "SALE", "UNO"), leg("3", "SALE", "SALE"),
        ])
        #expect(ProcedurePath.legs(of: sid, runway: "31", transition: "SALE").compactMap(\.fix) == ["TRES", "UNO", "SALE"])
        // Sin pista elegida: la primera que tenga.
        #expect(ProcedurePath.legs(of: sid, runway: nil, transition: nil).compactMap(\.fix) == ["UNO"])
    }

    @Test func puntosSinRepetir() {
        let legs = [leg("1", "RW13", nil, .atOrAbove(.feet(420))), leg("1", "RW13", "UNO", .atOrAbove(.feet(3_000)), 250), leg("3", "T", "UNO"), leg("3", "T", "DOS")]
        let wps = ProcedurePath.waypoints(legs) { ident, region in
            RouteWaypoint(ident: ident, region: region ?? "", coordinate: Coordinate(latitude: -34, longitude: ident == "UNO" ? -58 : -59))
        }
        #expect(wps.map(\.ident) == ["UNO", "DOS"])
        #expect(wps[0].restriction?.text == "3.000 ft o más · máx. 250 kt")
        #expect(wps[0].restriction?.shortText == "≥3000")
        #expect(wps[1].restriction == nil)
    }

    @Test func textosDeRestricciones() throws {
        #expect(Restriction(altitude: nil, speedKt: nil) == nil)
        #expect(Restriction(altitude: .other(code: "G", first: .feet(2_000), second: nil), speedKt: nil) == nil)
        let entre = try #require(Restriction(altitude: .between(lower: .flightLevel(100), upper: .flightLevel(150)), speedKt: nil))
        #expect(entre.shortText == "FL100–FL150")
        #expect(entre.lowerFt == 10_000 && entre.upperFt == 15_000)
        let justo = try #require(Restriction(altitude: .at(.feet(6_000)), speedKt: 210))
        #expect(justo.text == "a 6.000 ft · máx. 210 kt")
        #expect(justo.lowerFt == 6_000 && justo.upperFt == 6_000)
    }
}

@Suite("Avance sobre la ruta")
struct RouteProgressTests {
    let path = [
        RouteWaypoint(ident: "AAA", region: "SA", coordinate: Coordinate(latitude: -34, longitude: -58)),
        RouteWaypoint(ident: "BBB", region: "SA", coordinate: Coordinate(latitude: -34, longitude: -57)),
        RouteWaypoint(ident: "CCC", region: "SA", coordinate: Coordinate(latitude: -33, longitude: -57)),
    ]

    @Test func enMitadDelPrimerTramo() throws {
        let p = try #require(RouteProgress.compute(path: path, position: Coordinate(latitude: -34, longitude: -57.5)))
        #expect(p.next.ident == "BBB" && p.nextIndex == 1)
        #expect(abs(p.distanceToNextNm - 24.9) < 0.5)
        #expect(abs(p.remainingNm - (p.distanceToNextNm + 60)) < 0.5)
        #expect(abs(p.crossTrackNm) < 0.2)
    }

    @Test func corridoALaDerecha() throws {
        // Volando al este, el sur queda a la derecha.
        let p = try #require(RouteProgress.compute(path: path, position: Coordinate(latitude: -34.1, longitude: -57.5)))
        #expect(p.crossTrackNm > 5.5 && p.crossTrackNm < 6.5)
        let q = try #require(RouteProgress.compute(path: path, position: Coordinate(latitude: -33.5, longitude: -57.2)))
        // Volando al norte, el oeste queda a la izquierda.
        #expect(q.next.ident == "CCC")
        #expect(q.crossTrackNm < -9)
    }

    @Test func enElOrigenYAlLlegar() throws {
        let inicio = try #require(RouteProgress.compute(path: path, position: path[0].coordinate))
        #expect(inicio.next.ident == "BBB")
        #expect(abs(inicio.remainingNm - (49.7 + 60)) < 1)
        let fin = try #require(RouteProgress.compute(path: path, position: Coordinate(latitude: -33.01, longitude: -57)))
        #expect(fin.next.ident == "CCC" && fin.remainingNm < 1)
        #expect(RouteProgress.compute(path: [path[0]], position: path[0].coordinate) == nil)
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

    /// Las coordenadas reales tienen más de 6 decimales: se comparan como texto, no como números.
    @Test func coordenadasConMuchosDecimales() throws {
        let file = FMSFile(cycle: "2401", departure: "XORI", destination: "XDES", waypoints: [
            .init(type: 1, ident: "XORI", via: "ADEP", altitudeFt: 18, coordinate: Coordinate(latitude: -34.55888888, longitude: -58.41638888)),
            .init(type: 1, ident: "XDES", via: "ADES", altitudeFt: 1_604, coordinate: Coordinate(latitude: -31.31, longitude: -64.20833333)),
        ])
        let again = try FMSFile.parse(file.text)
        #expect(again != file)
        #expect(again.text == file.text)
    }

    @Test func transicionDeLaAproximacion() throws {
        var file = FMSFile(cycle: "2401", departure: "XORI", destination: "XDES", destinationRunway: "RW36", star: "DES1A",
                           approach: "R36", approachTransition: "DDDDD", waypoints: [])
        #expect(file.text.contains("APP R36\nAPPTRANS DDDDD\n"))
        #expect(try FMSFile.parse(file.text).approachTransition == "DDDDD")
        file.approach = nil
        #expect(!file.text.contains("APPTRANS"))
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
