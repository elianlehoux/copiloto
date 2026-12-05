import Foundation

/// Un punto de notificación (fix, intersección o punto visual) de `earth_fix.dat`.
public struct Fix: Hashable, Sendable {
    /// Identificador, por ejemplo "ASADA". Es único dentro de su región ICAO.
    public var ident: String
    /// Aeropuerto dueño del punto si es de área terminal, o `nil` si es en ruta ("ENRT").
    public var terminalArea: String?
    /// Región ICAO, por ejemplo "SA" para Argentina.
    public var region: String
    public var coordinate: Coordinate
    /// Tipo de punto según ARINC 424 5.42, empaquetado en un entero de 32 bits.
    public var typeCode: UInt32?
    /// Nombre impreso o hablado. En la mayoría de los puntos IFR es igual al identificador.
    public var name: String

    public init(ident: String, terminalArea: String?, region: String, coordinate: Coordinate, typeCode: UInt32?, name: String) {
        self.ident = ident
        self.terminalArea = terminalArea
        self.region = region
        self.coordinate = coordinate
        self.typeCode = typeCode
        self.name = name
    }

    public var isEnroute: Bool { terminalArea == nil }

    /// Los tres caracteres de ARINC 424 5.42 que vienen empaquetados en `typeCode`
    /// (byte menos significativo primero). Por ejemplo "W  " o "C  ".
    public var arincType: String? {
        guard let code = typeCode else { return nil }
        let bytes = [UInt8(code & 0xFF), UInt8((code >> 8) & 0xFF), UInt8((code >> 16) & 0xFF)]
        return String(decoding: bytes.map { $0 == 0 ? UInt8(ascii: " ") : $0 }, as: UTF8.self)
    }
}

/// Lector de `earth_fix.dat` (formatos XP FIX1101 y XP FIX1200).
///
/// Cada línea tiene: latitud, longitud, identificador, área terminal o "ENRT",
/// región ICAO, tipo de punto y, desde el formato 1200, el nombre (que puede tener espacios):
///
///     -34.512345678  -58.123456789  ASADA ENRT SA 2105430 ASADA
public enum FixParser {
    public static func parse(_ data: Data) -> ParseResult<Fix> {
        parseDatFile(data, parseLine: parseLine)
    }

    public static func parse(contentsOf url: URL) throws -> ParseResult<Fix> {
        parse(try TextLines.read(url))
    }

    static func parseLine(_ line: Substring) -> Fix? {
        let fields = whitespaceFields(line, maxFields: 7)
        guard fields.count >= 5,
              let lat = Double(fields[0]),
              let lon = Double(fields[1])
        else { return nil }
        let coordinate = Coordinate(latitude: lat, longitude: lon)
        guard coordinate.isValid else { return nil }

        let ident = String(fields[2])
        let area = fields[3] == "ENRT" ? nil : String(fields[3])
        let typeCode = fields.count >= 6 ? UInt32(fields[5]) : nil
        let name = fields.count >= 7 ? String(fields[6]) : ident
        return Fix(
            ident: ident,
            terminalArea: area,
            region: String(fields[4]),
            coordinate: coordinate,
            typeCode: typeCode,
            name: name
        )
    }
}
