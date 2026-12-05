import Foundation
import NavData

/// Viento de frente y cruzado para una cabecera, y la elección de pista por viento.
public struct RunwayWind: Hashable, Sendable {
    public var runway: String
    /// Rumbo verdadero de la pista.
    public var headingTrue: Double
    /// Positivo de frente, negativo de cola.
    public var headwindKt: Double
    /// Siempre positivo.
    public var crosswindKt: Double

    /// "9 kt de frente y 2 kt cruzado".
    public var text: String {
        let h = Int(headwindKt.rounded()), c = Int(crosswindKt.rounded())
        let main = h >= 0 ? "\(h) kt de frente" : "\(-h) kt de cola"
        return c > 0 ? "\(main) y \(c) kt cruzado" : main
    }
}

public enum RunwaySelector {
    /// Componentes del viento (dirección verdadera de donde viene) para cada cabecera de las pistas.
    public static func components(runways: [Runway], windDirection: Int, windSpeedKt: Int) -> [RunwayWind] {
        runways.filter { !$0.isWater && $0.ends.count == 2 }.flatMap { r -> [RunwayWind] in
            [(r.ends[0], r.ends[1]), (r.ends[1], r.ends[0])].map { from, to in
                let heading = Geo.initialCourse(from.coordinate, to.coordinate)
                let angle = (Double(windDirection) - heading) * .pi / 180
                return RunwayWind(runway: from.ident, headingTrue: heading,
                                  headwindKt: Double(windSpeedKt) * cos(angle),
                                  crosswindKt: abs(Double(windSpeedKt) * sin(angle)))
            }
        }
    }

    /// La cabecera con más viento de frente, sin pasar el límite de viento cruzado del avión.
    /// Con viento calmo o variable devuelve `nil`: se elige por procedimientos.
    /// `among` limita a las cabeceras que tienen salida o llegada publicada.
    public static func best(runways: [Runway], windDirection: Int?, windSpeedKt: Int, gustKt: Int? = nil,
                            maxCrosswindKt: Double, minLengthM: Double = 0, among: [String]? = nil) -> RunwayWind? {
        guard let dir = windDirection, windSpeedKt >= 4 else { return nil }
        let speed = max(windSpeedKt, gustKt ?? 0)
        let long = runways.filter { $0.lengthM >= minLengthM }
        var options = components(runways: long.isEmpty ? runways : long, windDirection: dir, windSpeedKt: speed)
        if let among, !among.isEmpty {
            let filtered = options.filter { o in among.contains { $0 == o.runway || ($0.hasSuffix("B") && o.runway.hasPrefix($0.prefix(2))) } }
            if !filtered.isEmpty { options = filtered }
        }
        let allowed = options.filter { $0.crosswindKt <= maxCrosswindKt }
        return (allowed.isEmpty ? options : allowed).max { $0.headwindKt < $1.headwindKt }
    }
}
