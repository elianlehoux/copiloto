import Foundation

/// Categoría de vuelo según techo y visibilidad (criterio de la FAA, el mismo que usa aviationweather.gov).
public enum FlightCategory: Int, Comparable, Sendable, CaseIterable {
    case vfr, mvfr, ifr, lifr

    public static func < (a: FlightCategory, b: FlightCategory) -> Bool { a.rawValue < b.rawValue }

    /// - Parameters:
    ///   - ceilingFt: base de la capa BKN, OVC o VV más baja; `nil` si no hay techo.
    ///   - visibilitySM: visibilidad en millas terrestres; `nil` si no se sabe.
    public init(ceilingFt: Int?, visibilitySM: Double?) {
        let c = ceilingFt ?? .max, v = visibilitySM ?? 10
        if c < 500 || v < 1 { self = .lifr } else if c < 1_000 || v < 3 { self = .ifr } else if c <= 3_000 || v <= 5 { self = .mvfr } else { self = .vfr }
    }

    public var code: String { ["VFR", "MVFR", "IFR", "LIFR"][rawValue] }

    /// Qué significa para alguien que empieza.
    public var meaning: String {
        switch self {
        case .vfr: return "buen tiempo"
        case .mvfr: return "nubes o visibilidad justas"
        case .ifr: return "techo bajo o poca visibilidad: aproximación por instrumentos"
        case .lifr: return "muy cerrado: puede que no se pueda aterrizar"
        }
    }
}

/// Un pronóstico de aeródromo (TAF) ya interpretado.
public struct Taf: Hashable, Sendable {
    public struct Period: Hashable, Sendable {
        public enum Change: String, Sendable {
            case base, from = "FM", becoming = "BECMG", temporary = "TEMPO", probability = "PROB"
        }
        public var from: Date
        public var to: Date
        public var change: Change
        public var probability: Int?
        /// `nil` si es variable.
        public var windDirection: Int?
        public var windSpeedKt: Int?
        public var gustKt: Int?
        /// Millas terrestres; "6+" se guarda como 6.
        public var visibilitySM: Double?
        /// Base de la capa BKN, OVC o VV más baja.
        public var ceilingFt: Int?
        /// Fenómenos ("RA", "TSRA", "BR"…). Vacío si el pronóstico dice que terminan (NSW).
        public var weather: String?
        /// Lo que dice de nubes (para el resumen): "NSC", "BKN008"…
        public var cloudText: String?

        public var category: FlightCategory { FlightCategory(ceilingFt: ceilingFt, visibilitySM: visibilitySM) }

        /// "viento 360° 10 kt, lluvia, techo 800 ft".
        public var summary: String {
            var parts: [String] = []
            if let speed = windSpeedKt {
                if speed == 0 {
                    parts.append("calma")
                } else {
                    let dir = windDirection.map { String(format: "%03d°", $0) } ?? "variable"
                    parts.append("viento \(dir) \(speed) kt" + (gustKt.map { " ráfagas \($0)" } ?? ""))
                }
            }
            if let w = weather, !w.isEmpty { parts.append(Taf.weatherText(w)) }
            if let c = ceilingFt {
                parts.append("techo \(c) ft")
            } else if let v = visibilitySM, v >= 6, (weather ?? "").isEmpty {
                parts.append("sin techo, buena visibilidad")
            }
            if let v = visibilitySM, v < 6 { parts.append(String(format: "visibilidad %.0f km", v * 1.609)) }
            return parts.joined(separator: ", ")
        }
    }

    public var icao: String
    public var raw: String
    public var validFrom: Date
    public var validTo: Date
    public var periods: [Period]

    /// Lo previsto a esa hora: el pronóstico principal y lo que "puede haber" (TEMPO, PROB).
    public func conditions(at date: Date) -> (main: Period?, possible: [Period]) {
        guard date >= validFrom, date <= validTo else { return (nil, []) }
        var main: Period?
        for p in periods where p.change == .base || p.change == .from || p.change == .becoming {
            guard p.from <= date else { continue }
            if p.change == .becoming, let current = main {
                main = current.merged(with: p)
            } else {
                main = p
            }
        }
        let possible = periods.filter { ($0.change == .temporary || $0.change == .probability) && $0.from <= date && date < $0.to }
        return (main, possible)
    }

    /// La peor categoría prevista a esa hora, contando lo que "puede haber".
    public func worstCategory(at date: Date) -> FlightCategory? {
        let c = conditions(at: date)
        let all = ([c.main].compactMap { $0 } + c.possible).map(\.category)
        return all.max()
    }

    static func weatherText(_ code: String) -> String {
        let map: [(String, String)] = [("TS", "tormenta"), ("SN", "nieve"), ("RA", "lluvia"), ("DZ", "llovizna"),
                                       ("FG", "niebla"), ("BR", "neblina"), ("HZ", "bruma"), ("SH", "chaparrones")]
        let found = map.filter { code.contains($0.0) }.map(\.1)
        var text = found.isEmpty ? code : found.joined(separator: " con ")
        if code.hasPrefix("+") { text += " fuerte" } else if code.hasPrefix("-") { text += " débil" }
        return text
    }
}

extension Taf.Period {
    /// BECMG cambia solo lo que nombra.
    func merged(with p: Taf.Period) -> Taf.Period {
        var m = self
        m.from = p.from
        if p.windSpeedKt != nil { m.windDirection = p.windDirection; m.windSpeedKt = p.windSpeedKt; m.gustKt = p.gustKt }
        if p.visibilitySM != nil { m.visibilitySM = p.visibilitySM }
        if p.cloudText != nil { m.ceilingFt = p.ceilingFt; m.cloudText = p.cloudText }
        if p.weather != nil { m.weather = p.weather }
        return m
    }
}

public enum TafDecoder {
    /// Lee la respuesta de `https://aviationweather.gov/api/data/taf?ids=…&format=json`.
    public static func decode(_ data: Data) throws -> [Taf] {
        let items = try JSONDecoder().decode([APITaf].self, from: data)
        return items.compactMap { t in
            guard let icao = t.icaoId, let raw = t.rawTAF, let from = t.validTimeFrom, let to = t.validTimeTo else { return nil }
            let periods = (t.fcsts ?? []).compactMap { f -> Taf.Period? in
                guard let a = f.timeFrom, let b = f.timeTo else { return nil }
                let change = f.fcstChange.flatMap(Taf.Period.Change.init(rawValue:)) ?? .base
                var visibility: Double?
                switch f.visib {
                case .number(let d): visibility = d
                case .text(let s): visibility = Double(s.replacingOccurrences(of: "+", with: ""))
                case nil: visibility = nil
                }
                let layers = f.clouds ?? []
                let ceilings = layers.filter { ["BKN", "OVC", "OVX", "VV"].contains($0.cover ?? "") }.compactMap(\.base)
                let vv = f.vertVis
                let ceiling = (ceilings + [vv].compactMap { $0 }).min()
                let cloudText = layers.isEmpty ? nil : layers.map { ($0.cover ?? "") + ($0.base.map { String(format: "%03d", $0 / 100) } ?? "") }.joined(separator: " ")
                return Taf.Period(
                    from: Date(timeIntervalSince1970: a), to: Date(timeIntervalSince1970: b), change: change,
                    probability: f.probability, windDirection: f.wdir?.int, windSpeedKt: f.wspd, gustKt: f.wgst,
                    visibilitySM: visibility, ceilingFt: ceiling,
                    weather: f.wxString.map { $0.replacingOccurrences(of: "NSW", with: "").trimmingCharacters(in: .whitespaces) },
                    cloudText: cloudText
                )
            }
            return Taf(icao: icao, raw: raw, validFrom: Date(timeIntervalSince1970: from), validTo: Date(timeIntervalSince1970: to), periods: periods)
        }
    }

    struct APITaf: Decodable {
        var icaoId: String?
        var rawTAF: String?
        var validTimeFrom: Double?
        var validTimeTo: Double?
        var fcsts: [APIPeriod]?
    }

    struct APIPeriod: Decodable {
        var timeFrom: Double?
        var timeTo: Double?
        var fcstChange: String?
        var probability: Int?
        var wdir: MetarDecoder.Flexible?
        var wspd: Int?
        var wgst: Int?
        var visib: MetarDecoder.Flexible?
        var vertVis: Int?
        var wxString: String?
        var clouds: [MetarDecoder.APICloud]?
    }
}

extension WeatherClient {
    /// Pronósticos de aviationweather.gov. Aeródromos chicos no tienen TAF: no aparecen en el resultado.
    public func tafs(for icaos: [String]) async throws -> [String: Taf] {
        var components = URLComponents(string: "https://aviationweather.gov/api/data/taf")!
        components.queryItems = [URLQueryItem(name: "ids", value: icaos.map { $0.uppercased() }.joined(separator: ",")),
                                 URLQueryItem(name: "format", value: "json")]
        let data = try await fetchData(components.url!)
        var result: [String: Taf] = [:]
        for t in try TafDecoder.decode(data) where result[t.icao] == nil { result[t.icao] = t }
        return result
    }
}
