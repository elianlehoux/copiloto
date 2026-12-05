import Foundation
import Testing
import NavData
import RouteEngine
@testable import PlanEngine

/// Una ruta inventada de unos 354 NM hacia el noroeste (rumbo ~300°), como Aeroparque–Córdoba.
let rutaNoroeste: [RouteWaypoint] = [
    RouteWaypoint(ident: "XORI", region: "SA", coordinate: Coordinate(latitude: -34.56, longitude: -58.42)),
    RouteWaypoint(ident: "AAAAA", region: "SA", coordinate: Coordinate(latitude: -34.10, longitude: -59.30)),
    RouteWaypoint(ident: "BBBBB", region: "SA", coordinate: Coordinate(latitude: -33.00, longitude: -61.20)),
    RouteWaypoint(ident: "CCCCC", region: "SA", coordinate: Coordinate(latitude: -31.80, longitude: -63.40)),
    RouteWaypoint(ident: "XDES", region: "SA", coordinate: Coordinate(latitude: -31.32, longitude: -64.21)),
]

@Suite("Plan de vuelo")
struct PlanEngineTests {
    @Test func reglaSemicircular() {
        let este = FlightPlanCalculator.validLevels(trueCourse: 90, rules: .ifr, upToFt: 41_000)
        let oeste = FlightPlanCalculator.validLevels(trueCourse: 300, rules: .ifr, upToFt: 41_000)
        #expect(este.contains(35_000) && este.contains(29_000) && este.contains(27_000))
        #expect(!este.contains(36_000))
        #expect(oeste.contains(36_000) && oeste.contains(30_000) && oeste.contains(28_000))
        #expect(!oeste.contains(29_000) && !oeste.contains(35_000))
        // VFR: +500 pies.
        #expect(FlightPlanCalculator.validLevels(trueCourse: 45, rules: .vfr, upToFt: 10_000) == [3_500, 5_500, 7_500, 9_500])
        #expect(FlightPlanCalculator.validLevels(trueCourse: 200, rules: .vfr, upToFt: 10_000) == [4_500, 6_500, 8_500])
    }

    @Test func rumboInicial() {
        let a = Coordinate(latitude: 0, longitude: 0)
        #expect(abs(Geo.initialCourse(a, Coordinate(latitude: 1, longitude: 0)) - 0) < 0.01)
        #expect(abs(Geo.initialCourse(a, Coordinate(latitude: 0, longitude: 1)) - 90) < 0.01)
        #expect(abs(Geo.initialCourse(a, Coordinate(latitude: 0, longitude: -1)) - 270) < 0.01)
    }

    @Test func nivelSegunDistancia() {
        let b738 = AircraftProfile.boeing738
        // Vuelo de 354 NM hacia el oeste: par y sin pasar de FL370.
        let medio = FlightPlanCalculator.suggestCruise(distanceNm: 354, trueCourse: 300, aircraft: b738, originElevationFt: 18, destinationElevationFt: 1_604)
        #expect(medio == 34_000)
        // Vuelo corto: bastante más bajo.
        let corto = FlightPlanCalculator.suggestCruise(distanceNm: 120, trueCourse: 300, aircraft: b738, originElevationFt: 18, destinationElevationFt: 100)
        #expect(corto < 20_000)
        // Vuelo largo hacia el este: el máximo preferido impar.
        let largo = FlightPlanCalculator.suggestCruise(distanceNm: 1_500, trueCourse: 80, aircraft: b738, originElevationFt: 0, destinationElevationFt: 0)
        #expect(largo == 37_000)
        // La Cessna no pasa de 9.500 pies.
        let c172 = FlightPlanCalculator.suggestCruise(distanceNm: 300, trueCourse: 80, aircraft: .cessna172, originElevationFt: 0, destinationElevationFt: 0)
        #expect(c172 <= 9_500)
    }

    @Test func perfilConTOCyTOD() {
        let plan = FlightPlanCalculator.calculate(FlightPlanInput(
            aircraft: .boeing738, path: rutaNoroeste, originElevationFt: 18, destinationElevationFt: 1_604))
        let g = plan.geometry
        #expect(plan.cruiseFL == 340)
        #expect(g.reachesCruise)
        #expect(abs(g.distanceNm - plan.distanceNm) < 0.01)
        #expect(g.climbNm > 100 && g.climbNm < 150)
        #expect(g.descentNm > 90 && g.descentNm < 130)
        let toc = plan.profile.first { $0.kind == .topOfClimb }
        let tod = plan.profile.first { $0.kind == .topOfDescent }
        #expect(toc != nil && tod != nil)
        #expect(toc!.distanceNm < tod!.distanceNm)
        #expect(plan.profile.first?.label == "XORI" && plan.profile.last?.label == "XDES")
        #expect(plan.profile.map(\.distanceNm) == plan.profile.map(\.distanceNm).sorted())
        // Una hora de vuelo, más o menos.
        #expect(plan.flightMinutes > 50 && plan.flightMinutes < 75)
    }

    @Test func combustibleYPesos() {
        let alternativo = AlternateAirport(ident: "XALT", name: "Alternativo", coordinate: Coordinate(latitude: -32.9, longitude: -60.8),
                                           elevationFt: 85, distanceNm: 200, longestRunwayM: 3_000)
        let plan = FlightPlanCalculator.calculate(FlightPlanInput(
            aircraft: .boeing738, path: rutaNoroeste, originElevationFt: 18, destinationElevationFt: 1_604, alternate: alternativo))
        let f = plan.fuel
        #expect(f.tripKg > 2_300 && f.tripKg < 3_500)
        #expect(f.taxiKg == 200)
        // Contingencia: 5 % del viaje o 5 minutos de espera, lo que sea más.
        #expect(f.contingencyKg >= f.tripKg * 0.05)
        // Reserva final: 30 minutos de espera, unos 1.100 kg.
        #expect(f.finalReserveKg > 900 && f.finalReserveKg < 1_300)
        #expect(f.alternateKg > 1_000 && f.alternateKg < 2_500)
        #expect(f.blockKg == f.taxiKg + f.tripKg + f.contingencyKg + f.alternateKg + f.finalReserveKg)
        #expect(f.blockKg.truncatingRemainder(dividingBy: 10) == 0)
        let w = plan.weights
        #expect(w.zeroFuelKg == 41_413 + 13_500)
        #expect(w.takeoffKg == w.zeroFuelKg + f.blockKg - f.taxiKg)
        #expect(w.landingKg == w.takeoffKg - f.tripKg)
        #expect(plan.warnings.isEmpty)
    }

    @Test func avisos() {
        // Demasiada carga y sin alternativo.
        let plan = FlightPlanCalculator.calculate(FlightPlanInput(
            aircraft: .boeing738, path: rutaNoroeste, originElevationFt: 18, destinationElevationFt: 1_604,
            cruiseFt: 35_000, payloadKg: 25_000))
        #expect(plan.warnings.contains { $0.contains("Sin aeropuerto alternativo") })
        #expect(plan.warnings.contains { $0.contains("Peso sin combustible") })
        // FL350 hacia el oeste no respeta la regla.
        #expect(plan.warnings.contains { $0.contains("regla semicircular") })
        #expect(plan.cruiseFL == 350)
    }

    @Test func vueloCortoNoLlegaAlNivel() {
        let corto = Array(rutaNoroeste.prefix(2))  // unos 50 NM
        let plan = FlightPlanCalculator.calculate(FlightPlanInput(
            aircraft: .boeing738, path: corto, originElevationFt: 18, destinationElevationFt: 18, cruiseFt: 36_000))
        #expect(!plan.geometry.reachesCruise)
        #expect(plan.geometry.cruiseFt < 36_000)
        #expect(plan.geometry.cruiseNm == 0)
        #expect(abs(plan.geometry.distanceNm - plan.distanceNm) < 0.01)
        #expect(plan.warnings.contains { $0.contains("es corto") })
    }

    @Test func cessnaEnKilos() {
        let plan = FlightPlanCalculator.calculate(FlightPlanInput(
            aircraft: .cessna172, path: Array(rutaNoroeste.prefix(3)), originElevationFt: 18, destinationElevationFt: 100))
        #expect(plan.cruiseFL <= 95)
        #expect(plan.fuel.blockKg < AircraftProfile.cessna172.maxFuelKg)
        #expect(plan.weights.takeoffKg <= AircraftProfile.cessna172.maxTakeoffKg)
    }

    @Test func aproximaciones() {
        #expect(ProcedureChoice.runway(ofApproach: "I13") == "13")
        #expect(ProcedureChoice.runway(ofApproach: "R31-Y") == "31")
        #expect(ProcedureChoice.runway(ofApproach: "I27L") == "27L")
        #expect(ProcedureChoice.runway(ofApproach: "VDM-A") == nil)
        #expect(ApproachKind(ident: "I13") < ApproachKind(ident: "R13"))
        #expect(ApproachKind(ident: "R13") < ApproachKind(ident: "D13"))
        #expect(ApproachKind(ident: "D13") < ApproachKind(ident: "N13"))

        func appr(_ id: String) -> Procedure { Procedure(kind: .approach, ident: id, legs: []) }
        let procs = AirportProcedures(
            icao: "XDES", sids: [], stars: [],
            approaches: [appr("R18"), appr("D36"), appr("I36"), appr("VDM-A")],
            runways: [
                RunwayInfo(ident: "RW18", threshold: nil, thresholdElevationFt: nil, landingSystemIdent: nil, landingSystemCategory: nil),
                RunwayInfo(ident: "RW36", threshold: nil, thresholdElevationFt: nil, landingSystemIdent: "IDES", landingSystemCategory: "1"),
            ],
            skippedLines: [], skippedCount: 0)
        #expect(ProcedureChoice.bestApproach(in: procs, runway: "36")?.ident == "I36")
        #expect(ProcedureChoice.bestApproach(in: procs, runway: "18")?.ident == "R18")
        // Sin viento: la pista con ILS.
        #expect(ProcedureChoice.arrivalRunway(in: procs, starRunways: []) == "36")
        // Si la llegada solo sirve para la 18, va la 18.
        #expect(ProcedureChoice.arrivalRunway(in: procs, starRunways: ["18"]) == "18")
    }

    @Test func milesConPunto() {
        #expect(FlightPlanCalculator.kg(62_732) == "62.732 kg")
        #expect(FlightPlanCalculator.kg(950) == "950 kg")
        #expect(FlightPlanCalculator.thousands(1_234_567) == "1.234.567")
    }
}

@Suite("Pista por viento")
struct RunwayWindTests {
    // Pista 18/36 exactamente norte-sur y una 09/27 corta.
    let pistas = [
        Runway(widthM: 45, surface: 1, ends: [
            RunwayEnd(ident: "18", coordinate: Coordinate(latitude: -31.0, longitude: -64.0)),
            RunwayEnd(ident: "36", coordinate: Coordinate(latitude: -31.03, longitude: -64.0)),
        ]),
        Runway(widthM: 30, surface: 1, ends: [
            RunwayEnd(ident: "09", coordinate: Coordinate(latitude: -31.01, longitude: -64.01)),
            RunwayEnd(ident: "27", coordinate: Coordinate(latitude: -31.01, longitude: -64.0)),
        ]),
    ]

    @Test func componentes() {
        let c = RunwaySelector.components(runways: pistas, windDirection: 360, windSpeedKt: 10)
        let r36 = c.first { $0.runway == "36" }!
        let r18 = c.first { $0.runway == "18" }!
        #expect(abs(r36.headingTrue - 0) < 0.5 || abs(r36.headingTrue - 360) < 0.5)
        #expect(abs(r36.headwindKt - 10) < 0.1 && r36.crosswindKt < 0.2)
        #expect(abs(r18.headwindKt + 10) < 0.1)
        #expect(r18.text == "10 kt de cola")
        let r09 = c.first { $0.runway == "09" }!
        #expect(abs(r09.crosswindKt - 10) < 0.2)
    }

    @Test func eligeDeFrente() {
        #expect(RunwaySelector.best(runways: pistas, windDirection: 10, windSpeedKt: 9, maxCrosswindKt: 33)?.runway == "36")
        #expect(RunwaySelector.best(runways: pistas, windDirection: 190, windSpeedKt: 12, maxCrosswindKt: 33)?.runway == "18")
        // Viento del este: la 09 lo tiene de frente, pero es corta para un 737.
        #expect(RunwaySelector.best(runways: pistas, windDirection: 90, windSpeedKt: 15, maxCrosswindKt: 33)?.runway == "09")
        #expect(RunwaySelector.best(runways: pistas, windDirection: 90, windSpeedKt: 15, maxCrosswindKt: 33, minLengthM: 1_800)?.runway != "09")
        // Calma o variable: decide el procedimiento.
        #expect(RunwaySelector.best(runways: pistas, windDirection: nil, windSpeedKt: 3, maxCrosswindKt: 33) == nil)
        #expect(RunwaySelector.best(runways: pistas, windDirection: 10, windSpeedKt: 2, maxCrosswindKt: 33) == nil)
        // Solo entre las que tienen procedimiento.
        #expect(RunwaySelector.best(runways: pistas, windDirection: 10, windSpeedKt: 9, maxCrosswindKt: 33, among: ["18"])?.runway == "18")
    }
}

@Suite("Viento en ruta")
struct WindTests {
    @Test func componenteDeColaYDeFrente() {
        // Ruta hacia el este por el ecuador.
        let path = [
            RouteWaypoint(ident: "A", region: "", coordinate: Coordinate(latitude: 0, longitude: 0)),
            RouteWaypoint(ident: "B", region: "", coordinate: Coordinate(latitude: 0, longitude: 2)),
        ]
        let deOeste = [WindVector(coordinate: Coordinate(latitude: 0, longitude: 1), directionDeg: 270, speedKt: 40)]
        let deEste = [WindVector(coordinate: Coordinate(latitude: 0, longitude: 1), directionDeg: 90, speedKt: 40)]
        let cruzado = [WindVector(coordinate: Coordinate(latitude: 0, longitude: 1), directionDeg: 0, speedKt: 40)]
        #expect(abs(WindComponent.along(path: path, winds: deOeste) - 40) < 0.5)   // de cola
        #expect(abs(WindComponent.along(path: path, winds: deEste) + 40) < 0.5)    // de frente
        #expect(abs(WindComponent.along(path: path, winds: cruzado)) < 0.5)
        #expect(WindComponent.along(path: path, winds: []) == 0)
    }

    @Test func vientoDeFrenteAlarga() {
        let calmo = FlightPlanCalculator.calculate(FlightPlanInput(
            aircraft: .boeing738, path: rutaNoroeste, originElevationFt: 18, destinationElevationFt: 1_604))
        let frente = FlightPlanCalculator.calculate(FlightPlanInput(
            aircraft: .boeing738, path: rutaNoroeste, originElevationFt: 18, destinationElevationFt: 1_604, windComponentKt: -50))
        let cola = FlightPlanCalculator.calculate(FlightPlanInput(
            aircraft: .boeing738, path: rutaNoroeste, originElevationFt: 18, destinationElevationFt: 1_604, windComponentKt: 50))
        #expect(frente.flightMinutes > calmo.flightMinutes + 3)
        #expect(cola.flightMinutes < calmo.flightMinutes - 3)
        #expect(frente.fuel.tripKg > calmo.fuel.tripKg)
        #expect(cola.fuel.tripKg < calmo.fuel.tripKg)
        #expect(abs(frente.geometry.distanceNm - frente.distanceNm) < 0.01)
        #expect(frente.windComponentKt == -50)
    }

    @Test func puntosDeMuestra() {
        let pts = WindComponent.samplePoints(path: rutaNoroeste)
        #expect(!pts.isEmpty && pts.count <= 6)
        let corto = WindComponent.samplePoints(path: Array(rutaNoroeste.prefix(2)))
        #expect(corto.count == 1)
    }

    @Test func nivelDePresion() {
        #expect(FlightPlanCalculator.validLevels(trueCourse: 0, rules: .ifr, upToFt: 41_000).last == 41_000)
    }
}

@Suite("Perfil con restricciones")
struct ProfileRestrictionTests {
    func ruta(_ cambios: [String: Restriction]) -> [RouteWaypoint] {
        rutaNoroeste.map { wp in
            var w = wp
            w.restriction = cambios[wp.ident]
            return w
        }
    }

    func plan(_ path: [RouteWaypoint]) -> FlightPlanResult {
        FlightPlanCalculator.calculate(FlightPlanInput(aircraft: .boeing738, path: path, originElevationFt: 18, destinationElevationFt: 1_604))
    }

    @Test func oMenosNivelaYBajaAntes() throws {
        let libre = plan(rutaNoroeste)
        let conLimites = plan(ruta([
            "AAAAA": try #require(Restriction(altitude: .atOrBelow(.feet(5_000)), speedKt: 250)),
            "CCCCC": try #require(Restriction(altitude: .atOrBelow(.flightLevel(100)), speedKt: nil)),
        ]))
        let a = try #require(conLimites.profile.first { $0.label == "AAAAA" })
        let c = try #require(conLimites.profile.first { $0.label == "CCCCC" })
        #expect(a.altitudeFt <= 5_000)
        #expect(a.restriction == "≤5000")
        #expect(c.altitudeFt <= 10_000)
        #expect(c.restriction == "≤FL100")
        // Nivela en 5.000 y después sube: el TOC queda más lejos; el TOD, más lejos del destino.
        #expect(conLimites.topOfClimbNm > libre.topOfClimbNm + 10)
        #expect(conLimites.topOfDescentNm > libre.topOfDescentNm + 10)
        #expect(conLimites.profile.contains { $0.kind == .bend })
        #expect(conLimites.warnings.contains { $0.contains("CCCCC") && $0.contains("antes de lo normal") })
        #expect(conLimites.profile.map(\.distanceNm) == conLimites.profile.map(\.distanceNm).sorted())
        #expect(conLimites.profile.first?.altitudeFt == 18 && conLimites.profile.last?.altitudeFt == 1_604)
    }

    @Test func laMORASubeElNivelSugeridoOAvisa() {
        let base = plan(rutaNoroeste)
        let mitad = base.distanceNm / 2
        let mora = [TerrainSample(distanceNm: 5, minimumSafeFt: 60_000), // en el ascenso: no cuenta
                    TerrainSample(distanceNm: mitad, minimumSafeFt: base.geometry.cruiseFt + 1_500)]
        func con(_ ac: AircraftProfile = .boeing738, nivel: Int? = nil, mora m: [TerrainSample]) -> FlightPlanResult {
            FlightPlanCalculator.calculate(FlightPlanInput(
                aircraft: ac, path: rutaNoroeste, originElevationFt: 18, destinationElevationFt: 1_604,
                cruiseFt: nivel, minimumSafe: m))
        }
        // Sin nivel elegido: sugiere uno por encima de la MORA y no hace falta avisar.
        let sugerido = con(mora: mora)
        #expect(sugerido.geometry.cruiseFt >= base.geometry.cruiseFt + 1_500)
        #expect(!sugerido.warnings.contains { $0.contains("altura mínima segura") })
        #expect(sugerido.minimumSafe.count == 2)
        // Con el nivel elegido a mano, avisa.
        let elegido = con(nivel: base.geometry.cruiseFt, mora: mora)
        #expect(elegido.warnings.contains { $0.contains("altura mínima segura") && $0.contains("\(Int(mitad)) NM") })
        #expect(!con(mora: [TerrainSample(distanceNm: mitad, minimumSafeFt: 9_000)]).warnings.contains { $0.contains("altura mínima segura") })
        // Si el avión no llega tan alto, lo dice.
        let cessna = con(.cessna172, mora: [TerrainSample(distanceNm: mitad, minimumSafeFt: 25_200)])
        #expect(cessna.warnings.contains { $0.contains("no llega tan alto") })
    }

    @Test func elNivelSugeridoRespetaElOMasDeLosProcedimientos() throws {
        let base = plan(rutaNoroeste)
        let pedido = base.geometry.cruiseFt + 3_000
        let p = plan(ruta(["CCCCC": try #require(Restriction(altitude: .atOrAbove(.feet(pedido)), speedKt: nil))]))
        #expect(p.suggestedCruiseFt >= pedido)
    }

    @Test func oMasAvisaSiNoLlega() throws {
        let p = plan(ruta(["AAAAA": try #require(Restriction(altitude: .atOrAbove(.flightLevel(200)), speedKt: nil))]))
        let a = try #require(p.profile.first { $0.label == "AAAAA" })
        #expect(a.altitudeFt >= 20_000)
        #expect(p.warnings.contains { $0.contains("AAAAA") && $0.contains("más pendiente") })
    }

    @Test func alturaDelPerfilEnUnPunto() {
        let p = plan(rutaNoroeste)
        #expect(p.plannedAltitudeFt(atNm: 0) == 18)
        #expect(p.plannedAltitudeFt(atNm: p.distanceNm) == 1_604)
        #expect(abs(p.plannedAltitudeFt(atNm: p.distanceNm / 2) - Double(p.geometry.cruiseFt)) < 1)
        // A mitad del ascenso, más o menos la mitad de la altura.
        let mitad = p.plannedAltitudeFt(atNm: p.topOfClimbNm / 2)
        #expect(mitad > 14_000 && mitad < 20_000)
    }

    @Test func sinRestriccionesNoCambia() {
        let p = plan(rutaNoroeste)
        #expect(abs(p.topOfClimbNm - p.geometry.climbNm) < 2)
        #expect(abs(p.topOfDescentNm - p.geometry.descentNm) < 2)
        #expect(!p.warnings.contains { $0.contains("pide") })
    }
}

@Suite("Guía de cabina")
struct CockpitGuideTests {
    /// La ruta noroeste armada como si viniera del motor, con salida y llegada.
    func ruta() -> RouteOption {
        let w = rutaNoroeste
        let sid = RouteProcedure(ident: "ORI1A", transition: "AAAAA", runways: ["13"], fix: w[1])
        let star = RouteProcedure(ident: "DES1A", transition: nil, runways: ["01"], fix: w[3])
        return RouteOption(origin: w[0], destination: w[4], sid: sid, star: star, start: w[1],
                           steps: [RouteStep(airway: "UW5", to: w[2]), RouteStep(airway: "UW5", to: w[3])],
                           distanceNm: 354, routeString: "ORI1A AAAAA UW5 CCCCC DES1A", airwayChanges: 0)
    }

    func entrada(_ avion: AircraftProfile) -> GuideInput {
        let r = ruta()
        let plan = FlightPlanCalculator.calculate(FlightPlanInput(aircraft: avion, route: r, originElevationFt: 18, destinationElevationFt: 1_604))
        return GuideInput(plan: plan, route: r, fmsName: "XORIXDES", departureRunway: "13", arrivalRunway: "01",
                          approach: "RNAV R01", transitionAltitudeFt: 3_000, originQnhHpa: 1016, destinationQnhHpa: 1013,
                          approachIdent: "R01", approachTransition: "CCCCC")
    }

    func valores(_ secciones: [GuideSection]) -> [String] { secciones.flatMap(\.steps).compactMap(\.value) }

    @Test func velocidadesDelBoeing() {
        let s = ReferenceSpeeds.compute(aircraft: .boeing738, takeoffKg: 60_000, landingKg: 57_000)
        #expect(s.takeoffFlaps == "5" && s.landingFlaps == "30")
        #expect(s.vr == 139 && s.v1 == 136 && s.v2 == 145)
        #expect(s.vref == 139 && s.vapp == 144)
        // Más pesado, más rápido.
        #expect(ReferenceSpeeds.compute(aircraft: .boeing738, takeoffKg: 75_000, landingKg: 64_000).vr > s.vr + 15)
        let c = ReferenceSpeeds.compute(aircraft: .cessna172, takeoffKg: 1_000, landingKg: 950)
        #expect(c.v1 == nil && c.vr == 55 && c.v2 == 74)
    }

    @Test func guiaDelBoeingConLosValoresDelPlan() {
        let g = entrada(.boeing738)
        let secciones = CockpitGuide.sections(g)
        #expect(secciones.map(\.title).starts(with: ["Antes de arrancar", "FMC: la ruta", "FMC: la ruta a mano (si no usás el archivo)",
                                                       "FMC: salida y llegada", "FMC: alturas (VNAV)"]))
        let v = valores(secciones)
        #expect(v.contains("XORIXDES"))
        #expect(v.contains("RW13 · ORI1A · AAAAA"))
        #expect(v.contains("DES1A · RNV01 · CCCCC"))
        #expect(v.contains("3000"))
        #expect(v.contains("\(g.plan.cruiseFL)"))
        #expect(v.contains("130"))
        #expect(v.contains("1016") && v.contains("1013"))
        #expect(v.contains("5") && v.contains("30"))
        #expect(v.contains(FlightPlanCalculator.kg(g.plan.fuel.blockKg)))
    }

    @Test func rutaAManoTeclaPorTecla() throws {
        let manual = try #require(CockpitGuide.sections(entrada(.boeing738)).first { $0.title.hasPrefix("FMC: la ruta a mano") })
        let v = manual.steps.compactMap(\.value)
        // Origen, destino, salida, un solo renglón por aerovía y la llegada con la aproximación primero.
        #expect(v == ["XORI", "XDES", "RW13 · ORI1A · AAAAA", "UW5 · CCCCC", "RNV01 · CCCCC · DES1A"])
        // Sin salida publicada, el primer renglón va directo al primer punto.
        var r = ruta()
        r.sid = nil
        #expect(CockpitGuide.airwayLegs(r).first?.via == nil)
        #expect(CockpitGuide.airwayLegs(r).first?.to == "AAAAA")
    }

    @Test func nombresDelFMC() {
        #expect(ProcedureChoice.fmcName(ofApproach: "R05") == "RNV05")
        #expect(ProcedureChoice.fmcName(ofApproach: "I19-X") == "ILS19-X")
        #expect(ProcedureChoice.fmcName(ofApproach: "D23-Y") == "VDM23-Y")
        #expect(ProcedureChoice.fmcName(ofApproach: "L19-Y") == "LOC19-Y")
        #expect(ProcedureChoice.fmcName(ofApproach: "Z05") == "Z05")
    }

    @Test func guiaDeLaCessnaYDelAirbus() {
        let c = CockpitGuide.sections(entrada(.cessna172))
        #expect(c.map(\.title).contains("G1000: el plan"))
        #expect(valores(c).contains { $0.hasSuffix(" L") })
        let a = CockpitGuide.sections(entrada(.airbusA333))
        #expect(a.map(\.title).contains("MCDU"))
        #expect(valores(a).contains("1+F"))
    }

    @Test func rumboDeLaPista() {
        #expect(CockpitGuide.heading(of: "13") == "130")
        #expect(CockpitGuide.heading(of: "01") == "010")
        #expect(CockpitGuide.heading(of: "31L") == "310")
        #expect(CockpitGuide.heading(of: nil) == nil)
    }
}
