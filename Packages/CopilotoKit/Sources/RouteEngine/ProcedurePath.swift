import Foundation
import NavData
import NavIndex

/// Restricción de altura y velocidad en un punto de una salida o una llegada.
public struct Restriction: Hashable, Sendable {
    public var altitude: AltitudeConstraint?
    public var speedKt: Int?

    /// `nil` si no queda nada que respetar (los códigos de aproximación se ignoran).
    public init?(altitude: AltitudeConstraint?, speedKt: Int?) {
        var alt = altitude
        if case .other = alt { alt = nil }
        guard alt != nil || speedKt != nil else { return nil }
        self.altitude = alt
        self.speedKt = speedKt
    }

    /// Altura mínima en pies, si la hay.
    public var lowerFt: Int? {
        switch altitude {
        case .at(let a), .atOrAbove(let a): return a.feet
        case .between(let lower, _): return lower.feet
        default: return nil
        }
    }

    /// Altura máxima en pies, si la hay.
    public var upperFt: Int? {
        switch altitude {
        case .at(let a), .atOrBelow(let a): return a.feet
        case .between(_, let upper): return upper.feet
        default: return nil
        }
    }

    /// Para leer: "3.000 ft o más · máx. 250 kt".
    public var text: String {
        var parts: [String] = []
        switch altitude {
        case .at(let a): parts.append("a \(Self.long(a))")
        case .atOrAbove(let a): parts.append("\(Self.long(a)) o más")
        case .atOrBelow(let a): parts.append("\(Self.long(a)) o menos")
        case .between(let l, let u): parts.append("entre \(Self.long(l)) y \(Self.long(u))")
        default: break
        }
        if let speedKt { parts.append("máx. \(speedKt) kt") }
        return parts.joined(separator: " · ")
    }

    /// Para el gráfico: "≥3000", "≤FL100", "FL100–FL150".
    public var shortText: String {
        switch altitude {
        case .at(let a): return Self.short(a)
        case .atOrAbove(let a): return "≥" + Self.short(a)
        case .atOrBelow(let a): return "≤" + Self.short(a)
        case .between(let l, let u): return Self.short(l) + "–" + Self.short(u)
        default: return speedKt.map { "\($0) kt" } ?? ""
        }
    }

    static func long(_ a: Altitude) -> String {
        switch a {
        case .flightLevel(let fl): return String(format: "FL%03d", fl)
        case .feet(let ft):
            let f = NumberFormatter()
            f.numberStyle = .decimal
            f.groupingSeparator = "."
            f.usesGroupingSeparator = true
            return (f.string(from: NSNumber(value: ft)) ?? "\(ft)") + " ft"
        }
    }

    static func short(_ a: Altitude) -> String {
        switch a {
        case .flightLevel(let fl): return String(format: "FL%03d", fl)
        case .feet(let ft): return "\(ft)"
        }
    }
}

/// Los puntos de una salida o una llegada publicada, en el orden en que se vuelan.
public enum ProcedurePath {
    /// Tramos para esa pista y esa transición en ruta: pista → común → transición en una salida,
    /// transición → común → pista en una llegada. Sin pista, usa la primera que tenga el procedimiento.
    public static func legs(of p: Procedure, runway: String?, transition: String?) -> [ProcedureLeg] {
        let names = p.transitions
        let runwayName = runwayTransition(names.filter { $0.hasPrefix("RW") }, runway: runway)
        func selected(_ t: String) -> Bool {
            t.isEmpty || t == "ALL" || t == runwayName || (transition != nil && t == transition)
        }
        func group(_ routeType: String) -> Int {
            switch routeType {
            case "1", "4", "7", "F": return 0
            case "3", "6", "9", "S", "V": return 2
            default: return 1
            }
        }
        return p.legs.enumerated()
            .filter { selected($0.element.transition) }
            .sorted { (group($0.element.routeType), $0.offset) < (group($1.element.routeType), $1.offset) }
            .map(\.element)
    }

    /// "13" → "RW13"; "13L" → "RW13L", o "RW13B" (todas las 13), o "RW13".
    static func runwayTransition(_ names: [String], runway: String?) -> String? {
        guard !names.isEmpty else { return nil }
        guard let runway = runway?.uppercased(), !runway.isEmpty else { return names.first }
        if names.contains("RW" + runway) { return "RW" + runway }
        let number = String(runway.prefix(while: \.isNumber))
        if names.contains("RW" + number + "B") { return "RW" + number + "B" }
        if names.contains("RW" + number) { return "RW" + number }
        return nil
    }

    /// Los puntos con coordenadas, sin repetir el mismo punto seguido.
    /// Los tramos sin punto (rumbo hasta una altura, vectores) no se dibujan.
    public static func waypoints(_ legs: [ProcedureLeg], resolve: (String, String?) -> RouteWaypoint?) -> [RouteWaypoint] {
        var result: [RouteWaypoint] = []
        for leg in legs {
            guard let ident = leg.fix, !ident.isEmpty, var wp = resolve(ident, leg.fixRegion) else { continue }
            wp.restriction = Restriction(altitude: leg.altitude, speedKt: leg.speedLimit)
            if let last = result.last, last.ident == wp.ident {
                if wp.restriction == nil { wp.restriction = last.restriction }
                result[result.count - 1] = wp
            } else {
                result.append(wp)
            }
        }
        return result
    }
}
