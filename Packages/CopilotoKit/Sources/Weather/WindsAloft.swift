import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Viento y temperatura en altura en un punto, de Open-Meteo (gratis, sin clave).
public struct WindAloft: Hashable, Sendable {
    public var latitude: Double
    public var longitude: Double
    /// Dirección verdadera de donde viene el viento.
    public var directionDeg: Double
    public var speedKt: Double
    public var temperatureC: Double?
    public var pressureHpa: Int
}

public enum PressureLevel {
    /// Niveles de presión que da Open-Meteo y su altitud aproximada en atmósfera estándar.
    public static let levels: [(hPa: Int, feet: Int)] = [
        (850, 4_800), (700, 9_900), (600, 13_800), (500, 18_300), (400, 23_600),
        (300, 30_100), (250, 34_000), (200, 38_700), (150, 44_600),
    ]

    /// El nivel de presión más cercano a una altitud.
    public static func nearest(toFeet ft: Int) -> Int {
        levels.min { abs($0.feet - ft) < abs($1.feet - ft) }!.hPa
    }
}

/// Pide viento en altura a Open-Meteo para varios puntos a la vez y lo guarda una hora.
public actor WindsAloftClient {
    public typealias Fetch = @Sendable (URL) async throws -> Data

    private let fetch: Fetch
    private var cache: [String: (WindAloft, Date)] = [:]
    private let maxAge: TimeInterval = 3_600

    public init(fetch: Fetch? = nil) {
        self.fetch = fetch ?? WeatherClient.urlSessionFetch
    }

    public func winds(at points: [(latitude: Double, longitude: Double)], altitudeFt: Int, now: Date = Date()) async throws -> [WindAloft] {
        let level = PressureLevel.nearest(toFeet: altitudeFt)
        func key(_ lat: Double, _ lon: Double) -> String { String(format: "%.1f|%.1f|%d", lat, lon, level) }
        var result: [WindAloft] = []
        var missing: [(Double, Double)] = []
        for p in points {
            if let (w, at) = cache[key(p.latitude, p.longitude)], now.timeIntervalSince(at) < maxAge { result.append(w) } else { missing.append((p.latitude, p.longitude)) }
        }
        guard !missing.isEmpty else { return result }
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: missing.map { String(format: "%.3f", $0.0) }.joined(separator: ",")),
            URLQueryItem(name: "longitude", value: missing.map { String(format: "%.3f", $0.1) }.joined(separator: ",")),
            URLQueryItem(name: "hourly", value: "wind_speed_\(level)hPa,wind_direction_\(level)hPa,temperature_\(level)hPa"),
            URLQueryItem(name: "wind_speed_unit", value: "kn"),
            URLQueryItem(name: "forecast_hours", value: "1"),
            URLQueryItem(name: "timezone", value: "GMT"),
        ]
        let data = try await fetch(components.url!)
        let decoded = try Self.decode(data, level: level)
        for (p, w) in zip(missing, decoded) {
            cache[key(p.0, p.1)] = (w, now)
            result.append(w)
        }
        return result
    }

    /// Open-Meteo devuelve un objeto si se pidió un punto y una lista si se pidieron varios.
    static func decode(_ data: Data, level: Int) throws -> [WindAloft] {
        struct Location: Decodable {
            var latitude: Double
            var longitude: Double
            var hourly: [String: [Double?]]?

            enum CodingKeys: String, CodingKey { case latitude, longitude, hourly }

            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                latitude = try c.decode(Double.self, forKey: .latitude)
                longitude = try c.decode(Double.self, forKey: .longitude)
                // "time" trae textos: se leen solo las series numéricas.
                var series: [String: [Double?]] = [:]
                if let h = try? c.nestedContainer(keyedBy: AnyKey.self, forKey: .hourly) {
                    for k in h.allKeys where k.stringValue != "time" {
                        series[k.stringValue] = try? h.decode([Double?].self, forKey: k)
                    }
                }
                hourly = series
            }
        }
        struct AnyKey: CodingKey {
            var stringValue: String
            var intValue: Int? { nil }
            init?(stringValue: String) { self.stringValue = stringValue }
            init?(intValue: Int) { nil }
        }
        let decoder = JSONDecoder()
        let locations: [Location]
        if let list = try? decoder.decode([Location].self, from: data) {
            locations = list
        } else {
            locations = [try decoder.decode(Location.self, from: data)]
        }
        return locations.compactMap { l in
            guard let speed = l.hourly?["wind_speed_\(level)hPa"]?.first ?? nil,
                  let dir = l.hourly?["wind_direction_\(level)hPa"]?.first ?? nil else { return nil }
            let temp = l.hourly?["temperature_\(level)hPa"]?.first ?? nil
            return WindAloft(latitude: l.latitude, longitude: l.longitude, directionDeg: dir, speedKt: speed, temperatureC: temp, pressureHpa: level)
        }
    }
}
