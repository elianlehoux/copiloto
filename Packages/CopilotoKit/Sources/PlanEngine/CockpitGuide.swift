import Foundation
import RouteEngine

/// Un paso de la guía: qué hacer, el valor a poner (si hay) y una aclaración corta.
public struct GuideStep: Hashable, Sendable {
    public var text: String
    public var value: String?
    public var detail: String?

    public init(_ text: String, value: String? = nil, detail: String? = nil) {
        self.text = text
        self.value = value
        self.detail = detail
    }
}

/// Un grupo de pasos ("FMC: la ruta", "Despegue"…). `symbol` es un nombre de SF Symbols.
public struct GuideSection: Hashable, Sendable, Identifiable {
    public var title: String
    public var symbol: String
    public var steps: [GuideStep]
    public var id: String { title }
}

/// Lo que necesita la guía, además del plan.
public struct GuideInput: Sendable {
    public var plan: FlightPlanResult
    public var route: RouteOption
    /// Nombre del .fms sin extensión ("SABESACO").
    public var fmsName: String
    public var departureRunway: String?
    public var arrivalRunway: String?
    /// "RNAV R01", "ILS I13"…
    public var approach: String?
    /// Identificador de la aproximación en los CIFP ("R05") y su transición ("IRETI"), para cargarla a mano.
    public var approachIdent: String?
    public var approachTransition: String?
    public var transitionAltitudeFt: Int?
    public var originQnhHpa: Int?
    public var destinationQnhHpa: Int?
    /// Cómo mostrar un peso en kg ("5.130 kg" o "11.310 lb").
    public var weight: @Sendable (Double) -> String

    public init(plan: FlightPlanResult, route: RouteOption, fmsName: String, departureRunway: String?, arrivalRunway: String?,
                approach: String?, transitionAltitudeFt: Int?, originQnhHpa: Int?, destinationQnhHpa: Int?,
                approachIdent: String? = nil, approachTransition: String? = nil,
                weight: @escaping @Sendable (Double) -> String = { FlightPlanCalculator.kg($0) }) {
        self.plan = plan
        self.route = route
        self.fmsName = fmsName
        self.departureRunway = departureRunway
        self.arrivalRunway = arrivalRunway
        self.approach = approach
        self.approachIdent = approachIdent
        self.approachTransition = approachTransition
        self.transitionAltitudeFt = transitionAltitudeFt
        self.originQnhHpa = originQnhHpa
        self.destinationQnhHpa = destinationQnhHpa
        self.weight = weight
    }
}

/// Guía de cabina paso a paso con los valores del plan, para alguien que recién empieza.
/// Sigue el FMC de X-Plane (manual del FMS de Laminar) y el G1000 de la Cessna.
public enum CockpitGuide {
    public static func sections(_ g: GuideInput) -> [GuideSection] {
        switch g.plan.aircraft.id {
        case "C172": return cessna(g)
        case "A333": return airbus(g)
        default: return boeing(g)
        }
    }

    // MARK: Boeing 737

    static func boeing(_ g: GuideInput) -> [GuideSection] {
        let p = g.plan, r = g.route
        let speeds = ReferenceSpeeds.compute(aircraft: p.aircraft, takeoffKg: p.weights.takeoffKg, landingKg: p.weights.landingKg)
        var out: [GuideSection] = [loadSection(g)]

        var ruta: [GuideStep] = [
            GuideStep("Abrí el FMC (la pantallita entre los dos pilotos) y apretá INDEX → ROUTE MENU → CO ROUTE LIST."),
            GuideStep("Elegí el plan", value: g.fmsName, detail: "En la lista aparece cortado, como «\(g.fmsName).F». Apretá la tecla de al lado."),
            GuideStep("Arriba tiene que decir ACT FPLN: la ruta ya quedó activa.", detail: "Si se prende la luz de EXEC, apretala."),
        ]
        let path = r.fullPath
        if path.count > 2 {
            ruta.append(GuideStep("En LEGS revisá que los puntos sean los del mapa", value: "\(path[1].ident) … \(path[path.count - 2].ident)",
                                  detail: "Si ves «DISCONTINUITY» hay un salto: apretá DEL y la tecla de esa línea, y después EXEC."))
        }
        out.append(GuideSection(title: "FMC: la ruta", symbol: "list.bullet.rectangle", steps: ruta))
        out.append(manualRoute(g))

        var procs: [GuideStep] = []
        if let sid = r.sid {
            let parts = [g.departureRunway.map { "RW" + $0 }, sid.ident, sid.transition].compactMap { $0 }
            procs.append(GuideStep("DEP ARR → DEP \(r.origin.ident): pista, salida y transición", value: parts.joined(separator: " · "),
                                   detail: "Vienen con el plan: al lado tiene que decir <ACT>. Si faltan, elegilas y EXEC."))
        }
        if let star = r.star {
            let parts = [star.ident, g.approachIdent.map(ProcedureChoice.fmcName(ofApproach:)) ?? g.approach, g.approachTransition].compactMap { $0 }
            procs.append(GuideStep("DEP ARR → ARR \(r.destination.ident): llegada y aproximación", value: parts.joined(separator: " · "),
                                   detail: "También vienen con el plan. Si en \(r.destination.ident) se usa otra pista, cambiala en el crucero y EXEC."))
        }
        if !procs.isEmpty { out.append(GuideSection(title: "FMC: salida y llegada", symbol: "point.topleft.down.to.point.bottomright.curvepath", steps: procs)) }

        var vnav: [GuideStep] = []
        if let ta = g.transitionAltitudeFt {
            vnav.append(GuideStep("CLB: escribí la altitud de transición y apretá la tecla de TRANS ALT (derecha, arriba)", value: "\(ta)",
                                  detail: "El FMC trae 18000, la de EE. UU. Acá es \(thousands(ta)) ft. Después EXEC."))
        }
        vnav.append(GuideStep("CRZ: escribí la altura de crucero y apretá la tecla de CRZ ALT (derecha, arriba)", value: "\(p.cruiseFL)",
                              detail: "Queda FL\(p.cruiseFL): \(thousands(p.geometry.cruiseFt)) ft con el altímetro en 1013. Después EXEC."))
        vnav.append(GuideStep("Límite de velocidad bajo 10.000 ft", value: "250/10000",
                              detail: "Ya viene cargado en CLB y DES\(g.transitionAltitudeFt.map { $0 < 10_000 ? " (con la transición baja se ve 250/FL100)" : "" } ?? "")."))
        out.append(GuideSection(title: "FMC: alturas (VNAV)", symbol: "arrow.up.and.down", steps: vnav))

        out.append(GuideSection(title: "Panel del piloto automático", symbol: "slider.horizontal.3", steps: [
            baroStep(g),
            GuideStep("F/D en ON (los dos) y A/T en ARM."),
            GuideStep("Velocidad (IAS)", value: "\(speeds.v2)", detail: "Es la V2: la que vas a mantener al subir."),
            GuideStep("Rumbo (HDG)", value: heading(of: g.departureRunway) ?? "el de la pista", detail: g.departureRunway.map { "El de la pista \($0)." }),
            GuideStep("Altura (ALT)", value: "\(p.geometry.cruiseFt)", detail: "La de crucero. Si el control te da otra, poné esa."),
        ]))

        out.append(GuideSection(title: "Despegue", symbol: "airplane.departure", steps: [
            GuideStep("Flaps", value: speeds.takeoffFlaps),
            GuideStep("V1 · VR · V2", value: "\(speeds.v1 ?? speeds.vr) · \(speeds.vr) · \(speeds.v2)",
                      detail: "Aproximadas para \(g.weight(p.weights.takeoffKg)) al nivel del mar. El 737 de X-Plane no las calcula."),
            GuideStep("Motores a fondo (TO/GA). En VR tirá suave hasta unos 15° de nariz arriba."),
            GuideStep("Con ascenso positivo, tren arriba. A 400 ft: LNAV. A 1.000 ft: VNAV, piloto automático (CMD A) y flaps arriba de a poco."),
        ]))

        var cruise: [GuideStep] = [
            GuideStep("Empezá a bajar (TOD)", value: "a \(Int(p.topOfDescentNm)) NM de \(r.destination.ident)",
                      detail: "VNAV baja solo si antes bajaste el ALT del panel."),
        ]
        if let qnh = g.destinationQnhHpa {
            cruise.append(GuideStep("Bajando del nivel de transición, altímetro al QNH de \(r.destination.ident)", value: "\(qnh)"))
        }
        out.append(GuideSection(title: "Crucero y descenso", symbol: "arrow.down.right", steps: cruise))

        out.append(GuideSection(title: "Aterrizaje", symbol: "airplane.arrival", steps: landingSteps(g, speeds)))
        return out
    }

    // MARK: Airbus A330

    /// La ruta cargada a mano, tecla por tecla, para quien no quiere usar el archivo. Probado en el 737 de X-Plane 12.4.
    static func manualRoute(_ g: GuideInput) -> GuideSection {
        let r = g.route
        var steps: [GuideStep] = [
            GuideStep("Apretá RTE (la página dice FPLN). Escribí la salida y apretá la tecla de ORIGIN (izquierda, arriba).", value: r.origin.ident,
                      detail: "Lo que escribís aparece abajo de todo. Para borrarlo, mantené apretada CLR. Si ya había una ruta, esto la borra."),
            GuideStep("Escribí el destino y apretá la tecla de DEST (derecha, arriba).", value: r.destination.ident),
        ]
        if let sid = r.sid {
            let parts = [g.departureRunway.map { "RW" + $0 }, sid.ident, sid.transition].compactMap { $0 }
            steps.append(GuideStep("DEP ARR → DEP \(r.origin.ident): tocá la pista (derecha), la salida (izquierda) y su transición. EXEC.",
                                   value: parts.joined(separator: " · ")))
        }
        let legs = airwayLegs(r)
        if !legs.isEmpty {
            steps.append(GuideStep("RTE, página 2 (NEXT PAGE). En el primer renglón vacío: la aerovía con la tecla de VIA (izquierda) y el punto con la de TO (derecha).",
                                   detail: "Si va directo a un punto, solo TO."))
            for leg in legs {
                if let via = leg.via {
                    steps.append(GuideStep("VIA · TO", value: "\(via) · \(leg.to)"))
                } else {
                    steps.append(GuideStep("Directo: solo TO", value: leg.to))
                }
            }
        }
        if let star = r.star {
            let app = g.approachIdent.map(ProcedureChoice.fmcName(ofApproach:))
            let parts = [app, g.approachTransition, star.ident].compactMap { $0 }
            steps.append(GuideStep("DEP ARR → ARR \(r.destination.ident): primero la aproximación (derecha) y su transición, después la llegada (izquierda). EXEC.",
                                   value: parts.joined(separator: " · "),
                                   detail: "Al elegir la aproximación, la lista de llegadas se achica. Si no las ves, NEXT PAGE."))
        }
        steps.append(GuideStep("En LEGS revisá que no haya «DISCONTINUITY».", detail: "Si hay una, apretá DEL, la tecla de ese renglón y EXEC."))
        return GuideSection(title: "FMC: la ruta a mano (si no usás el archivo)", symbol: "keyboard", steps: steps)
    }

    /// Tramos de aerovía para cargar en VIA/TO: los puntos seguidos de la misma aerovía van en un solo renglón.
    static func airwayLegs(_ r: RouteOption) -> [(via: String?, to: String)] {
        var out: [(via: String?, to: String)] = []
        if r.sid == nil { out.append((nil, r.start.ident)) }
        for step in r.steps {
            if let via = step.airway, let last = out.last, last.via == via {
                out[out.count - 1].to = step.to.ident
            } else {
                out.append((step.airway, step.to.ident))
            }
        }
        return out
    }

    static func airbus(_ g: GuideInput) -> [GuideSection] {
        let p = g.plan, r = g.route
        let speeds = ReferenceSpeeds.compute(aircraft: p.aircraft, takeoffKg: p.weights.takeoffKg, landingKg: p.weights.landingKg)
        func tonnes(_ kg: Double) -> String { String(format: "%.1f", kg / 1000) }
        var mcdu: [GuideStep] = [
            GuideStep("En el MCDU: INIT → CO RTE", value: g.fmsName, detail: "La guía completa del A330 llega más adelante; acá están los valores."),
            GuideStep("CRZ FL", value: "\(p.cruiseFL)"),
        ]
        if let ta = g.transitionAltitudeFt { mcdu.append(GuideStep("TRANS ALT", value: "\(ta)")) }
        mcdu.append(GuideStep("ZFW (en toneladas)", value: tonnes(p.weights.zeroFuelKg)))
        mcdu.append(GuideStep("Combustible (BLOCK, en toneladas)", value: tonnes(p.fuel.blockKg)))
        if let sid = r.sid { mcdu.append(GuideStep("F-PLN → salida", value: [g.departureRunway, sid.ident, sid.transition].compactMap { $0 }.joined(separator: " · "))) }
        if let star = r.star { mcdu.append(GuideStep("F-PLN → llegada", value: [star.ident, g.approach].compactMap { $0 }.joined(separator: " · "))) }
        return [
            loadSection(g),
            GuideSection(title: "MCDU", symbol: "list.bullet.rectangle", steps: mcdu),
            GuideSection(title: "Despegue", symbol: "airplane.departure", steps: [
                baroStep(g),
                GuideStep("Flaps", value: speeds.takeoffFlaps),
                GuideStep("V1 · VR · V2 (en PERF TAKE OFF)", value: "\(speeds.v1 ?? speeds.vr) · \(speeds.vr) · \(speeds.v2)",
                          detail: "Aproximadas para \(g.weight(p.weights.takeoffKg)) al nivel del mar."),
            ]),
            GuideSection(title: "Aterrizaje", symbol: "airplane.arrival", steps: landingSteps(g, speeds)),
        ]
    }

    // MARK: Cessna 172 (G1000)

    static func cessna(_ g: GuideInput) -> [GuideSection] {
        let p = g.plan, r = g.route
        let speeds = ReferenceSpeeds.compute(aircraft: p.aircraft, takeoffKg: p.weights.takeoffKg, landingKg: p.weights.landingKg)
        let liters = Int((p.fuel.blockKg / p.aircraft.fuelDensityKgPerL).rounded())
        return [
            GuideSection(title: "Antes de arrancar", symbol: "fuelpump", steps: [
                GuideStep("Combustible a bordo", value: "\(g.weight(p.fuel.blockKg)) · \(liters) L", detail: "Lo carga «Volar en X-Plane»."),
                GuideStep("Carga (vos, pasajeros y equipaje)", value: g.weight(p.weights.payloadKg)),
            ]),
            GuideSection(title: "G1000: el plan", symbol: "list.bullet.rectangle", steps: [
                GuideStep("En la pantalla de la derecha apretá FPL y después MENU."),
                GuideStep("Elegí el plan guardado", value: g.fmsName, detail: "Después «Activate Flight Plan» y ENT."),
                GuideStep("Revisá que los puntos sean los del mapa de Copiloto."),
            ]),
            GuideSection(title: "Despegue", symbol: "airplane.departure", steps: [
                baroStep(g),
                GuideStep("Altura de crucero", value: "\(thousands(p.geometry.cruiseFt)) ft"),
                GuideStep("Flaps", value: speeds.takeoffFlaps),
                GuideStep("Rotación", value: "\(speeds.vr) kt"),
                GuideStep("Subí a", value: "\(speeds.v2) kt", detail: "Es la de mejor ascenso (Vy)."),
            ]),
            GuideSection(title: "Aterrizaje", symbol: "airplane.arrival", steps: [
                GuideStep("Empezá a bajar", value: "a \(Int(p.topOfDescentNm)) NM de \(r.destination.ident)"),
                g.destinationQnhHpa.map { GuideStep("Altímetro al QNH de \(r.destination.ident)", value: "\($0)") },
                GuideStep("Flaps", value: speeds.landingFlaps),
                GuideStep("En la final", value: "\(speeds.vapp) kt", detail: "Cruzando el umbral, unos \(speeds.vref) kt."),
            ].compactMap { $0 }),
        ]
    }

    // MARK: Partes comunes

    static func loadSection(_ g: GuideInput) -> GuideSection {
        let p = g.plan
        return GuideSection(title: "Antes de arrancar", symbol: "fuelpump", steps: [
            GuideStep("Combustible a bordo", value: g.weight(p.fuel.blockKg),
                      detail: "Lo carga «Volar en X-Plane». Si arrancaste desde X-Plane: menú del avión → Peso, balance y combustible."),
            GuideStep("Carga (pasajeros y bodega)", value: g.weight(p.weights.payloadKg)),
            GuideStep("Peso sin combustible (ZFW)", value: g.weight(p.weights.zeroFuelKg)),
        ])
    }

    static func baroStep(_ g: GuideInput) -> GuideStep {
        let origin = g.route.origin.ident
        let ta = g.transitionAltitudeFt.map { "Al pasar \(thousands($0)) ft subiendo, cambiá a STD (1013)." } ?? "Arriba de la altitud de transición, STD (1013)."
        return GuideStep("Altímetro (BARO)", value: g.originQnhHpa.map { "\($0)" } ?? "el QNH de \(origin)",
                         detail: "El QNH de \(origin) ahora. \(ta)")
    }

    static func landingSteps(_ g: GuideInput, _ s: ReferenceSpeeds) -> [GuideStep] {
        var steps = [
            GuideStep("Flaps", value: s.landingFlaps),
            GuideStep("VREF · velocidad de aproximación", value: "\(s.vref) · \(s.vapp) kt",
                      detail: "Aproximadas para \(g.weight(g.plan.weights.landingKg))."),
        ]
        if let app = g.approach {
            let ils = app.hasPrefix("ILS") || app.hasPrefix("LOC")
            steps.append(GuideStep("Aproximación", value: [app, g.arrivalRunway.map { "pista \($0)" }].compactMap { $0 }.joined(separator: " · "),
                                   detail: ils ? "Con el avión alineado, APP en el panel: sigue el ILS solo." : "LNAV y VNAV hasta los mínimos; los últimos metros, a mano."))
        }
        return steps
    }

    /// "13" → "130", "01" → "010", "31L" → "310".
    static func heading(of runway: String?) -> String? {
        guard let runway, let n = Int(runway.prefix(while: \.isNumber)), (1...36).contains(n) else { return nil }
        return String(format: "%03d", n * 10)
    }

    static func thousands(_ v: Int) -> String { FlightPlanCalculator.thousands(v) }
}
