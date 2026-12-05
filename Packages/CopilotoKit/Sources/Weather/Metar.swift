import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Un METAR ya interpretado, tal como lo da aviationweather.gov (API JSON pública y gratuita).
public struct Metar: Hashable, Sendable {
    public struct Cloud: Hashable, Sendable {
        /// FEW, SCT, BKN, OVC, CAVOK…
        public var cover: String
        public var baseFt: Int?
    }

    public var icao: String
    public var raw: String
    public var observed: Date
    /// Dirección verdadera de donde viene el viento; `nil` si es variable (VRB).
    public var windDirection: Int?
    public var windSpeedKt: Int
    public var gustKt: Int?
    /// Visibilidad como la reporta la API ("6+" = más de 6 millas, o un número).
    public var visibility: String
    public var qnhHpa: Double?
    public var temperatureC: Double?
    public var dewpointC: Double?
    public var cover: String?
    public var clouds: [Cloud]
    /// VFR, MVFR, IFR o LIFR.
    public var flightCategory: String?

    public var isCalm: Bool { windSpeedKt <= 2 }

    /// "Viento de 010° a 9 kt", "viento variable a 2 kt", "calma".
    public var windText: String {
        if windSpeedKt == 0 { return "calma" }
        let gust = gustKt.map { " con ráfagas de \($0)" } ?? ""
        guard let dir = windDirection else { return "viento variable a \(windSpeedKt) kt\(gust)" }
        return String(format: "viento de %03d° a %d kt", dir, windSpeedKt) + gust
    }

    /// Resumen corto en castellano.
    public var summary: String {
        var parts = [windText]
        if cover == "CAVOK" {
            parts.append("CAVOK (cielo y visibilidad OK)")
        } else if let lowest = clouds.first(where: { ["BKN", "OVC"].contains($0.cover) }), let base = lowest.baseFt {
            parts.append("techo \(lowest.cover) a \(base) ft")
        }
        if let t = temperatureC { parts.append("\(Int(t.rounded())) °C") }
        if let q = qnhHpa { parts.append("QNH \(Int(q.rounded()))") }
        return parts.joined(separator: ", ")
    }
}

public enum MetarDecoder {
    /// Lee la respuesta de `https://aviationweather.gov/api/data/metar?ids=…&format=json`.
    public static func decode(_ data: Data) throws -> [Metar] {
        let items = try JSONDecoder().decode([APIMetar].self, from: data)
        return items.compactMap { m in
            guard let icao = m.icaoId, let raw = m.rawOb else { return nil }
            return Metar(
                icao: icao, raw: raw,
                observed: Date(timeIntervalSince1970: m.obsTime ?? 0),
                windDirection: m.wdir?.int,
                windSpeedKt: m.wspd ?? 0,
                gustKt: m.wgst,
                visibility: m.visib?.text ?? "",
                qnhHpa: m.altim,
                temperatureC: m.temp,
                dewpointC: m.dewp,
                cover: m.cover,
                clouds: (m.clouds ?? []).map { Metar.Cloud(cover: $0.cover ?? "", baseFt: $0.base) },
                flightCategory: m.fltCat
            )
        }
    }

    /// Valores que la API manda a veces como número y a veces como texto ("VRB", "6+").
    enum Flexible: Decodable {
        case number(Double)
        case text(String)

        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let d = try? c.decode(Double.self) { self = .number(d) } else { self = .text(try c.decode(String.self)) }
        }

        var int: Int? {
            if case .number(let d) = self { return Int(d) }
            return nil
        }

        var text: String {
            switch self {
            case .number(let d): return d == d.rounded() ? String(Int(d)) : String(d)
            case .text(let s): return s
            }
        }
    }

    struct APIMetar: Decodable {
        var icaoId: String?
        var rawOb: String?
        var obsTime: Double?
        var wdir: Flexible?
        var wspd: Int?
        var wgst: Int?
        var visib: Flexible?
        var altim: Double?
        var temp: Double?
        var dewp: Double?
        var cover: String?
        var clouds: [APICloud]?
        var fltCat: String?
    }

    struct APICloud: Decodable {
        var cover: String?
        var base: Int?
    }
}

/// Pide METAR a aviationweather.gov y los guarda 10 minutos, así no se repiten pedidos.
public actor WeatherClient {
    public typealias Fetch = @Sendable (URL) async throws -> Data

    private let fetch: Fetch
    private var cache: [String: (Metar, Date)] = [:]
    private let maxAge: TimeInterval = 600

    public init(fetch: Fetch? = nil) {
        self.fetch = fetch ?? WeatherClient.urlSessionFetch
    }

    public func metars(for icaos: [String], now: Date = Date()) async throws -> [String: Metar] {
        let wanted = Set(icaos.map { $0.uppercased() })
        var result: [String: Metar] = [:]
        var missing: [String] = []
        for icao in wanted.sorted() {
            if let (m, at) = cache[icao], now.timeIntervalSince(at) < maxAge { result[icao] = m } else { missing.append(icao) }
        }
        if !missing.isEmpty {
            var components = URLComponents(string: "https://aviationweather.gov/api/data/metar")!
            components.queryItems = [URLQueryItem(name: "ids", value: missing.joined(separator: ",")),
                                     URLQueryItem(name: "format", value: "json")]
            let data = try await fetch(components.url!)
            for m in try MetarDecoder.decode(data) {
                cache[m.icao] = (m, now)
                result[m.icao] = m
            }
        }
        return result
    }

    /// Para otros pedidos del mismo cliente (TAF).
    func fetchData(_ url: URL) async throws -> Data { try await fetch(url) }

    static let urlSessionFetch: Fetch = { url in
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.setValue("Copiloto/0.1", forHTTPHeaderField: "User-Agent")
        return try await withCheckedThrowingContinuation { continuation in
            URLSession.shared.dataTask(with: request) { data, response, error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let http = response as? HTTPURLResponse, http.statusCode != 200 {
                    continuation.resume(throwing: URLError(.badServerResponse))
                } else {
                    continuation.resume(returning: data ?? Data())
                }
            }.resume()
        }
    }
}
