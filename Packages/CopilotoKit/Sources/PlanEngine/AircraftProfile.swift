import Foundation

/// Rendimiento simplificado de un avión, para calcular nivel, tiempos, combustible y pesos.
///
/// Son valores iniciales aproximados (manuales públicos, OpenAP y planes de SimBrief) para los aviones
/// que trae X-Plane 12. Se calibran comparando con vuelos reales en el simulador.
/// Los consumos valen para `referenceWeightKg`; con más o menos peso se ajustan solos.
public struct AircraftProfile: Codable, Hashable, Sendable, Identifiable {
    public enum Category: String, Codable, Sendable {
        case jet
        case piston
    }

    public var id: String
    public var name: String
    /// Ruta del .acf dentro de la carpeta de X-Plane, para iniciar el vuelo por la Web API.
    public var xplanePath: String
    public var category: Category

    public var ceilingFt: Int
    /// Nivel más alto que conviene en un vuelo normal (no siempre el techo).
    public var maxPreferredFL: Int

    public var climbRateFpm: Double
    public var climbTASKt: Double
    public var climbFuelKgH: Double
    public var cruiseTASKt: Double
    public var cruiseMach: Double?
    public var cruiseFuelKgH: Double
    public var descentTASKt: Double
    public var descentFuelKgH: Double
    /// Millas de descenso por cada 1000 pies (regla de 3 a 1).
    public var descentNmPer1000Ft: Double
    /// Consumo en espera a baja altura: se usa para la aproximación y las reservas.
    public var holdingFuelKgH: Double
    public var taxiFuelKg: Double
    public var approachMinutes: Double
    public var finalReserveMinutes: Double

    public var operatingEmptyKg: Double
    public var maxZeroFuelKg: Double
    public var maxTakeoffKg: Double
    public var maxLandingKg: Double
    public var maxFuelKg: Double
    public var fuelDensityKgPerL: Double
    public var typicalPayloadKg: Double
    public var referenceWeightKg: Double

    public var minRunwayM: Double
    public var maxCrosswindKt: Double

    /// Los tres aviones de X-Plane 12 con los que arranca Copiloto.
    public static let builtIn: [AircraftProfile] = [.boeing738, .airbusA333, .cessna172]

    public static func named(_ id: String) -> AircraftProfile? {
        builtIn.first { $0.id.caseInsensitiveCompare(id) == .orderedSame }
    }

    public static let boeing738 = AircraftProfile(
        id: "B738", name: "Boeing 737-800",
        xplanePath: "Aircraft/Laminar Research/Boeing 737-800/b738.acf",
        category: .jet, ceilingFt: 41_000, maxPreferredFL: 370,
        climbRateFpm: 1_600, climbTASKt: 360, climbFuelKgH: 4_800,
        cruiseTASKt: 450, cruiseMach: 0.78, cruiseFuelKgH: 2_500,
        descentTASKt: 280, descentFuelKgH: 720, descentNmPer1000Ft: 3.3,
        holdingFuelKgH: 2_300, taxiFuelKg: 200, approachMinutes: 6, finalReserveMinutes: 30,
        operatingEmptyKg: 41_413, maxZeroFuelKg: 62_732, maxTakeoffKg: 79_010, maxLandingKg: 66_361,
        maxFuelKg: 20_894, fuelDensityKgPerL: 0.803, typicalPayloadKg: 13_500, referenceWeightKg: 65_000,
        minRunwayM: 1_800, maxCrosswindKt: 33
    )

    public static let airbusA333 = AircraftProfile(
        id: "A333", name: "Airbus A330-300",
        xplanePath: "Aircraft/Laminar Research/Airbus A330-300/A330.acf",
        category: .jet, ceilingFt: 41_000, maxPreferredFL: 390,
        climbRateFpm: 1_500, climbTASKt: 360, climbFuelKgH: 10_000,
        cruiseTASKt: 470, cruiseMach: 0.82, cruiseFuelKgH: 5_800,
        descentTASKt: 290, descentFuelKgH: 1_600, descentNmPer1000Ft: 3.3,
        holdingFuelKgH: 5_000, taxiFuelKg: 400, approachMinutes: 6, finalReserveMinutes: 30,
        operatingEmptyKg: 124_500, maxZeroFuelKg: 175_000, maxTakeoffKg: 242_000, maxLandingKg: 187_000,
        maxFuelKg: 109_185, fuelDensityKgPerL: 0.785, typicalPayloadKg: 27_000, referenceWeightKg: 200_000,
        minRunwayM: 2_500, maxCrosswindKt: 38
    )

    public static let cessna172 = AircraftProfile(
        id: "C172", name: "Cessna 172 SP",
        xplanePath: "Aircraft/Laminar Research/Cessna 172 SP/Cessna_172SP.acf",
        category: .piston, ceilingFt: 14_000, maxPreferredFL: 95,
        climbRateFpm: 600, climbTASKt: 80, climbFuelKgH: 30,
        cruiseTASKt: 115, cruiseMach: nil, cruiseFuelKgH: 25,
        descentTASKt: 120, descentFuelKgH: 18, descentNmPer1000Ft: 4,
        holdingFuelKgH: 20, taxiFuelKg: 4, approachMinutes: 5, finalReserveMinutes: 45,
        operatingEmptyKg: 767, maxZeroFuelKg: 1_111, maxTakeoffKg: 1_111, maxLandingKg: 1_111,
        maxFuelKg: 145, fuelDensityKgPerL: 0.72, typicalPayloadKg: 170, referenceWeightKg: 1_050,
        minRunwayM: 500, maxCrosswindKt: 15
    )
}
