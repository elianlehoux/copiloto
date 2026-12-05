import Foundation

/// Flaps y velocidades de referencia para el despegue y el aterrizaje.
///
/// Los aviones de X-Plane no calculan V1, VR y V2 en el FMC: estas son aproximaciones
/// a nivel del mar y con atmósfera estándar, para practicar. En pistas altas o con calor son mayores.
public struct ReferenceSpeeds: Hashable, Sendable {
    public var takeoffFlaps: String
    /// Velocidad de decisión (`nil` en avionetas).
    public var v1: Int?
    /// Rotación: se tira suave del bastón.
    public var vr: Int
    /// Velocidad de ascenso inicial con un motor (en avionetas, la de mejor ascenso Vy).
    public var v2: Int
    public var landingFlaps: String
    /// Velocidad de referencia de aterrizaje.
    public var vref: Int
    /// Velocidad para volar la aproximación final.
    public var vapp: Int

    public static func compute(aircraft: AircraftProfile, takeoffKg: Double, landingKg: Double) -> ReferenceSpeeds {
        let tow = takeoffKg / 1000, lw = landingKg / 1000
        switch aircraft.id {
        case "A333":
            let vr = 146 + 0.33 * (tow - 200)
            let vls = 135 + 0.3 * (lw - 180)
            return ReferenceSpeeds(takeoffFlaps: "1+F", v1: round(vr - 5), vr: round(vr), v2: round(vr + 5),
                                   landingFlaps: "FULL", vref: round(vls), vapp: round(vls + 5))
        case "C172":
            return ReferenceSpeeds(takeoffFlaps: "0° (10° en pista corta)", v1: nil, vr: 55, v2: 74,
                                   landingFlaps: "30°", vref: 61, vapp: 65)
        default:
            // Boeing 737-800, flaps 5 para despegar y 30 para aterrizar.
            let vr = 146 + 1.35 * (tow - 65)
            let vref = 73 + 1.15 * lw
            return ReferenceSpeeds(takeoffFlaps: "5", v1: round(vr - 3), vr: round(vr), v2: round(vr + 6),
                                   landingFlaps: "30", vref: round(vref), vapp: round(vref + 5))
        }
    }

    private static func round(_ v: Double) -> Int { Int(v.rounded()) }
}
