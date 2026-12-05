import Foundation

/// Resultado de la prueba de datos de navegación de la fase 0.
public struct NavDataReport: Sendable {
    public var source: NavDataSource
    /// Ciclo AIRAC según el encabezado de `earth_fix.dat`.
    public var cycle: String?
    /// Ciclo según `cycle_info.txt`, si existe.
    public var cycleInfo: String?
    public var fixFormatVersion: Int?
    public var fixes: [Fix]
    public var fixesSkipped: Int
    public var airwaySegments: [AirwaySegment]
    public var airwaysSkipped: Int
    /// Cantidad de aerovías distintas (por nombre).
    public var airwayCount: Int
    public var cifpAirportCount: Int
    /// Procedimientos del aeropuerto de prueba, o `nil` si no tiene archivo CIFP.
    public var airport: AirportProcedures?
    public var fixesSeconds: Double
    public var airwaysSeconds: Double
    public var cifpSeconds: Double

    public var enrouteFixCount: Int { fixes.lazy.filter(\.isEnroute).count }
}

public enum NavDataProbe {
    /// Busca los datos dentro de la carpeta de X-Plane y lee puntos, aerovías y el CIFP de un aeropuerto.
    public static func run(xplaneRoot: URL, airport icao: String = "SABE") throws -> NavDataReport {
        let source = try NavDataLocator.locate(xplaneRoot: xplaneRoot)
        let clock = ContinuousClock()

        var fixResult: ParseResult<Fix>!
        let fixesTime = try clock.measure { fixResult = try FixParser.parse(contentsOf: source.fixFile) }

        var airwayResult: ParseResult<AirwaySegment>!
        let airwaysTime = try clock.measure { airwayResult = try AirwayParser.parse(contentsOf: source.airwayFile) }

        var airport: AirportProcedures?
        let cifpFile = source.cifpFile(icao: icao)
        let cifpTime = try clock.measure {
            if FileManager.default.fileExists(atPath: cifpFile.path) {
                airport = try CIFPParser.parse(contentsOf: cifpFile)
            }
        }

        let airwayNames = Set(airwayResult.items.flatMap(\.names))
        return NavDataReport(
            source: source,
            cycle: fixResult.header?.cycle,
            cycleInfo: NavDataLocator.cycleFromCycleInfo(in: source.folder),
            fixFormatVersion: fixResult.header?.version,
            fixes: fixResult.items,
            fixesSkipped: fixResult.skippedCount,
            airwaySegments: airwayResult.items,
            airwaysSkipped: airwayResult.skippedCount,
            airwayCount: airwayNames.count,
            cifpAirportCount: NavDataLocator.cifpAirportCount(in: source),
            airport: airport,
            fixesSeconds: fixesTime.seconds,
            airwaysSeconds: airwaysTime.seconds,
            cifpSeconds: cifpTime.seconds
        )
    }
}

extension Duration {
    /// Duración en segundos, con decimales.
    public var inSeconds: Double { seconds }

    var seconds: Double {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}
