import Foundation

/// Una posición en grados decimales. Norte y este son positivos.
public struct Coordinate: Hashable, Sendable, Codable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    public var isValid: Bool {
        (-90...90).contains(latitude) && (-180...180).contains(longitude)
    }
}

/// Las dos primeras líneas de los archivos `earth_*.dat`:
///
///     I
///     1200 Version - data cycle 2401, build 20231229, metadata FixXP1200. Copyright ...
public struct FileHeader: Hashable, Sendable {
    /// Versión del formato, por ejemplo 1200 o 1101.
    public var version: Int
    /// Ciclo AIRAC de cuatro dígitos (año y número de ciclo), por ejemplo "2401".
    public var cycle: String?
    /// Fecha de armado de los datos, por ejemplo "20231229".
    public var build: String?

    public init(version: Int, cycle: String?, build: String?) {
        self.version = version
        self.cycle = cycle
        self.build = build
    }

    /// Lee el encabezado de la segunda línea. Devuelve `nil` si no tiene la forma esperada.
    public static func parse(versionLine line: String) -> FileHeader? {
        let digits = line.prefix { $0.isNumber }
        guard let version = Int(digits) else { return nil }
        return FileHeader(
            version: version,
            cycle: firstMatch(after: "cycle", in: line, length: 4),
            build: firstMatch(after: "build", in: line, length: 8)
        )
    }

    /// Busca la primera tanda de `length` dígitos que aparece después de `keyword`.
    private static func firstMatch(after keyword: String, in line: String, length: Int) -> String? {
        guard let range = line.range(of: keyword, options: .caseInsensitive) else { return nil }
        let rest = line[range.upperBound...].drop { !$0.isNumber }
        let number = rest.prefix { $0.isNumber }
        return number.count == length ? String(number) : nil
    }
}

/// Resultado de leer un archivo: lo que se entendió y las líneas que no.
public struct ParseResult<Item: Sendable>: Sendable {
    public var header: FileHeader?
    public var items: [Item]
    /// Números de línea (desde 1) que no se pudieron leer. Se guardan hasta 50.
    public var skippedLines: [Int]
    /// Total de líneas descartadas, aunque no se guarden todas.
    public var skippedCount: Int

    public init(header: FileHeader?, items: [Item], skippedLines: [Int], skippedCount: Int) {
        self.header = header
        self.items = items
        self.skippedLines = skippedLines
        self.skippedCount = skippedCount
    }
}

public enum NavDataError: Error, Equatable, Sendable {
    case fileNotFound(String)
    case unreadable(String)
}

extension NavDataError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .fileNotFound(let path): return "No encontré el archivo \(path)"
        case .unreadable(let path): return "No pude leer el archivo \(path)"
        }
    }
}

/// Recorre las líneas de un archivo de texto sin copiar todo a un `String` gigante.
/// Quita el `\r` final si el archivo viene con fin de línea de Windows.
enum TextLines {
    static func forEach(in data: Data, _ body: (_ lineNumber: Int, _ line: Substring) -> Bool) {
        let text = String(decoding: data, as: UTF8.self)
        var number = 0
        // En Swift "\r\n" es un solo carácter, así que se corta por cualquier fin de línea.
        for rawLine in text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline) {
            number += 1
            var line = rawLine
            if line.last == "\r" { line = line.dropLast() }
            if !body(number, line) { return }
        }
    }

    static func read(_ url: URL) throws -> Data {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw NavDataError.fileNotFound(url.path)
        }
        do {
            return try Data(contentsOf: url, options: .mappedIfSafe)
        } catch {
            throw NavDataError.unreadable(url.path)
        }
    }
}

/// Corta una línea por espacios o tabulaciones.
/// Con `maxFields`, el último campo se queda con el resto de la línea (para nombres con espacios).
func whitespaceFields(_ line: Substring, maxFields: Int = .max) -> [Substring] {
    var fields: [Substring] = []
    var index = line.startIndex
    while index < line.endIndex {
        while index < line.endIndex, line[index] == " " || line[index] == "\t" {
            index = line.index(after: index)
        }
        guard index < line.endIndex else { break }
        if fields.count == maxFields - 1 {
            var end = line.endIndex
            while end > index, line[line.index(before: end)] == " " || line[line.index(before: end)] == "\t" {
                end = line.index(before: end)
            }
            fields.append(line[index..<end])
            break
        }
        let start = index
        while index < line.endIndex, line[index] != " ", line[index] != "\t" {
            index = line.index(after: index)
        }
        fields.append(line[start..<index])
    }
    return fields
}

/// Lee los archivos `earth_*.dat` que comparten la misma estructura:
/// línea 1 con "I" o "A", línea 2 con la versión, datos, y un "99" al final.
func parseDatFile<Item>(
    _ data: Data,
    parseLine: (Substring) -> Item?
) -> ParseResult<Item> {
    var header: FileHeader?
    var items: [Item] = []
    var skipped: [Int] = []
    var skippedCount = 0

    TextLines.forEach(in: data) { number, line in
        if number == 1 { return true }
        if number == 2 {
            header = FileHeader.parse(versionLine: String(line))
            return true
        }
        let trimmed = line.drop { $0 == " " || $0 == "\t" }
        if trimmed.isEmpty { return true }
        if trimmed == "99" || trimmed.hasPrefix("99 ") { return false }
        if let item = parseLine(trimmed) {
            items.append(item)
        } else {
            skippedCount += 1
            if skipped.count < 50 { skipped.append(number) }
        }
        return true
    }
    return ParseResult(header: header, items: items, skippedLines: skipped, skippedCount: skippedCount)
}
