import Foundation
import NavData

/// Tipo de aproximación según la primera letra del nombre en el CIFP ("I13" = ILS pista 13).
/// El orden es la preferencia: primero ILS, después localizador, RNAV, VOR y NDB.
public enum ApproachKind: Int, Comparable, Sendable, CaseIterable {
    case ils, gls, localizer, rnav, vor, ndb, other

    public static func < (a: ApproachKind, b: ApproachKind) -> Bool { a.rawValue < b.rawValue }

    public init(ident: String) {
        switch ident.first {
        case "I": self = .ils
        case "J": self = .gls
        case "L", "X", "U", "B": self = .localizer
        case "R", "H", "P": self = .rnav
        case "D", "S", "V": self = .vor
        case "N", "Q": self = .ndb
        default: self = .other
        }
    }

    /// Nombre corto para mostrar.
    public var name: String {
        switch self {
        case .ils: return "ILS"
        case .gls: return "GLS"
        case .localizer: return "LOC"
        case .rnav: return "RNAV"
        case .vor: return "VOR"
        case .ndb: return "NDB"
        case .other: return "Otra"
        }
    }
}

public enum ProcedureChoice {
    /// Pista de una aproximación: "I13" → "13", "R31-Y" → "31", "I27L" → "27L". Las de circuito ("VDM-A") no tienen.
    public static func runway(ofApproach ident: String) -> String? {
        let body = ident.dropFirst()
        let digits = body.prefix { $0.isNumber }
        guard digits.count == 2 else { return nil }
        var result = String(digits)
        if let side = body.dropFirst(2).first, "LRC".contains(side) { result.append(side) }
        return result
    }

    /// Cómo aparece en el FMC del 737 de X-Plane: "R05" → "RNV05", "I19-X" → "ILS19-X", "D23-Y" → "VDM23-Y".
    public static func fmcName(ofApproach ident: String) -> String {
        let prefix: [Character: String] = ["I": "ILS", "L": "LOC", "R": "RNV", "D": "VDM", "V": "VOR", "N": "NDB"]
        guard let first = ident.first, let name = prefix[first] else { return ident }
        return name + ident.dropFirst()
    }

    /// Transición de la aproximación que empalma con la llegada: la que lleva el nombre del último punto
    /// de la STAR que tenga una (así no queda un salto entre la llegada y la aproximación).
    public static func approachTransition(of approach: Procedure, arrivalFixes: [String]) -> String? {
        let names = Set(approach.transitions.filter { !$0.isEmpty && $0 != "ALL" })
        return arrivalFixes.reversed().first { names.contains($0) }
    }

    /// La mejor aproximación para una pista (o para cualquiera si no se pide una).
    public static func bestApproach(in procedures: AirportProcedures, runway: String?) -> Procedure? {
        procedures.approaches
            .filter { p in
                guard let r = Self.runway(ofApproach: p.ident) else { return false }
                return runway == nil || r == runway
            }
            .min { ApproachKind(ident: $0.ident) < ApproachKind(ident: $1.ident) }
    }

    /// Pista de llegada sin datos de viento: entre las que sirve la llegada (o todas), la que tiene
    /// la mejor aproximación. Con el METAR se elige por viento (próximamente).
    public static func arrivalRunway(in procedures: AirportProcedures, starRunways: [String]) -> String? {
        let all = procedures.runways.map(\.number)
        var candidates = starRunways.flatMap { r -> [String] in
            r.hasSuffix("B") ? all.filter { $0.hasPrefix(r.prefix(2)) } : [r]
        }
        if candidates.isEmpty { candidates = all }
        if candidates.isEmpty {
            candidates = procedures.approaches.compactMap { runway(ofApproach: $0.ident) }
        }
        var best: (String, ApproachKind)?
        for r in candidates {
            let kind = bestApproach(in: procedures, runway: r).map { ApproachKind(ident: $0.ident) } ?? .other
            if best == nil || kind < best!.1 { best = (r, kind) }
        }
        return best?.0
    }
}
