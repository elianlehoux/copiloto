import Foundation

/// Lo que importa de un archivo .acf para cargar el avión: tanques y estaciones de carga.
/// Los .acf guardan los pesos en libras.
public struct AircraftFile: Hashable, Sendable {
    public struct Tank: Hashable, Sendable {
        public var index: Int
        public var name: String
        public var capacityKg: Double
    }

    public var emptyKg: Double
    public var maxFuelKg: Double
    public var maxWeightKg: Double
    /// Solo los tanques que existen (con capacidad).
    public var tanks: [Tank]
    /// Nombres de las estaciones de carga, en orden ("Pax fore", "Cargo aft"…).
    public var payloadStations: [String]

    static let kgPerLb = 0.45359237

    public static func parse(_ text: String) -> AircraftFile {
        var values: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) where line.hasPrefix("P acf/_") {
            let parts = line.dropFirst(2).split(separator: " ", maxSplits: 1)
            guard parts.count == 2 else { continue }
            values[String(parts[0])] = String(parts[1]).trimmingCharacters(in: .whitespaces)
        }
        func number(_ key: String) -> Double { Double(values[key] ?? "") ?? 0 }
        let maxFuel = number("acf/_m_fuel_max_tot") * kgPerLb
        var tanks: [Tank] = []
        for i in 0..<9 {
            let ratio = number("acf/_tank_rat/\(i)")
            guard ratio > 0 else { continue }
            tanks.append(Tank(index: i, name: values["acf/_tank_name/\(i)"] ?? "Tanque \(i + 1)", capacityKg: ratio * maxFuel))
        }
        var stations: [String] = []
        for i in 0..<9 {
            guard let name = values["acf/_fixed_name/\(i)"], !name.isEmpty else { break }
            stations.append(name)
        }
        return AircraftFile(emptyKg: number("acf/_m_empty") * kgPerLb, maxFuelKg: maxFuel,
                            maxWeightKg: number("acf/_m_max") * kgPerLb, tanks: tanks, payloadStations: stations)
    }

    /// Reparte el combustible como en un avión de línea: primero las alas (parejas), después
    /// los auxiliares, después el central y por último el resto. Devuelve un valor por índice de tanque (9).
    public func fuelPerTank(totalKg: Double) -> [Double] {
        func group(_ name: String) -> Int {
            let n = name.lowercased()
            if n.contains("center") || n.contains("centre") || n.contains("ctr") { return 2 }
            if n.contains("aux") { return 1 }
            if n.contains("trim") || n.contains("tail") { return 3 }
            if n.contains("left") || n.contains("right") || n.contains("wing") || n.contains("main") { return 0 }
            return 3
        }
        var result = [Double](repeating: 0, count: 9)
        var remaining = min(totalKg, tanks.reduce(0) { $0 + $1.capacityKg })
        for g in 0...3 {
            let members = tanks.filter { group($0.name) == g }
            let capacity = members.reduce(0) { $0 + $1.capacityKg }
            guard capacity > 0, remaining > 0 else { continue }
            let share = min(remaining, capacity)
            for t in members { result[t.index] = share * t.capacityKg / capacity }
            remaining -= share
        }
        return result
    }

    /// Reparte la carga: en aviones de línea parejo entre pasajeros (80 %) y bodegas (20 %);
    /// en avionetas, 85 kg por asiento en orden y lo que sobra al equipaje. Un valor por estación (9).
    public func payloadPerStation(totalKg: Double, airliner: Bool) -> [Double] {
        var result = [Double](repeating: 0, count: 9)
        guard !payloadStations.isEmpty, totalKg > 0 else { return result }
        let isCargo: (String) -> Bool = { let n = $0.lowercased(); return n.contains("cargo") || n.contains("bag") }
        let cargo = payloadStations.indices.filter { isCargo(payloadStations[$0]) }
        let seats = payloadStations.indices.filter { !isCargo(payloadStations[$0]) && !payloadStations[$0].lowercased().contains("crew") }
        if airliner {
            let toSeats = seats.isEmpty ? 0 : (cargo.isEmpty ? totalKg : totalKg * 0.8)
            for i in seats { result[i] = toSeats / Double(seats.count) }
            let rest = totalKg - toSeats
            let targets = cargo.isEmpty ? seats : cargo
            for i in targets { result[i] += rest / Double(targets.count) }
        } else {
            var remaining = totalKg
            for i in seats where remaining > 0 {
                let w = min(85, remaining)
                result[i] = w
                remaining -= w
            }
            if remaining > 0, let bag = cargo.first ?? seats.last { result[bag] += remaining }
        }
        return result
    }
}

/// Cómo arrancar un vuelo en X-Plane 12.4+ (`POST /api/v3/flight`).
/// Formato: developer.x-plane.com/article/flight-initialization-api
public struct FlightStart: Encodable, Sendable {
    public enum Start: Sendable {
        case ramp(airport: String, ramp: String)
        case runway(airport: String, runway: String)
    }

    public enum WeatherChoice: Sendable {
        case real
        /// Preset de X-Plane: "vfr_few_clouds", "vfr_scattered", "marginal_vfr_overcast"…
        case preset(String)
    }

    public var aircraftPath: String
    public var start: Start
    public var payloadKg: [Double]
    public var fuelKg: [Double]
    public var enginesRunning: Bool
    public var weather: WeatherChoice?
    public var useSystemTime: Bool

    public init(aircraftPath: String, start: Start, payloadKg: [Double], fuelKg: [Double], enginesRunning: Bool = false,
                weather: WeatherChoice? = nil, useSystemTime: Bool = true) {
        self.aircraftPath = aircraftPath
        self.start = start
        self.payloadKg = payloadKg
        self.fuelKg = fuelKg
        self.enginesRunning = enginesRunning
        self.weather = weather
        self.useSystemTime = useSystemTime
    }

    enum Keys: String, CodingKey {
        case aircraft, ramp_start, runway_start, weight, engine_status, weather, use_system_time
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(["path": aircraftPath], forKey: .aircraft)
        switch start {
        case .ramp(let airport, let ramp): try c.encode(["airport_id": airport, "ramp": ramp], forKey: .ramp_start)
        case .runway(let airport, let runway): try c.encode(["airport_id": airport, "runway": runway], forKey: .runway_start)
        }
        func rounded(_ list: [Double]) -> [Double] { list.prefix(9).map { ($0 * 10).rounded() / 10 } }
        try c.encode(["payload_weight_in_kilograms": rounded(payloadKg), "fueltank_weight_in_kilograms": rounded(fuelKg)], forKey: .weight)
        try c.encode(["all_engines": ["running": enginesRunning]], forKey: .engine_status)
        switch weather {
        case .real: try c.encode("use_real_weather", forKey: .weather)
        case .preset(let name): try c.encode(PresetWeather(definition: name), forKey: .weather)
        case nil: break
        }
        if useSystemTime { try c.encode(true, forKey: .use_system_time) }
    }

    struct PresetWeather: Encodable {
        var definition: String
        var vertical_speed_in_thermal_in_feet_per_minute = 0.0
        var wave_height_in_meters = 0.5
        var wave_direction_in_degrees = 0.0
        var terrain_state = "dry"
        var variation_across_region_percentage = 0.0
        var evolution_over_time_enum = "static"
    }

    /// El cuerpo que espera la Web API: `{"data": {...}}`.
    public func body() throws -> Data {
        struct Wrapper: Encodable { var data: FlightStart }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(Wrapper(data: self))
    }
}
