import Foundation

/// Qué sabe hacer el X-Plane que está abierto, según `GET /api/capabilities`.
public struct Capabilities: Equatable, Sendable {
    /// Versiones de la API, por ejemplo ["v1", "v2", "v3"].
    public var apiVersions: [String]
    /// Versión de X-Plane, por ejemplo "12.4.0". Las versiones 12.1.1 a 12.1.3 no la informan.
    public var xplaneVersion: String?

    public init(apiVersions: [String], xplaneVersion: String?) {
        self.apiVersions = apiVersions
        self.xplaneVersion = xplaneVersion
    }

    /// La versión de API más nueva que entendemos.
    public var bestVersion: String? {
        ["v3", "v2", "v1"].first { apiVersions.contains($0) }
    }

    /// Iniciar un vuelo desde la app (`POST /flight`) requiere la API v3, que llegó con X-Plane 12.4.
    public var canStartFlights: Bool { apiVersions.contains("v3") }
}

/// Dónde está el avión ahora.
public struct AircraftPosition: Equatable, Sendable {
    public var latitude: Double
    public var longitude: Double
    /// Altura sobre el nivel del mar, en pies.
    public var altitudeFt: Double
    /// Rumbo verdadero en grados.
    public var headingTrue: Double
    /// Velocidad sobre el terreno, en nudos.
    public var groundSpeedKt: Double

    public init(latitude: Double, longitude: Double, altitudeFt: Double, headingTrue: Double, groundSpeedKt: Double) {
        self.latitude = latitude
        self.longitude = longitude
        self.altitudeFt = altitudeFt
        self.headingTrue = headingTrue
        self.groundSpeedKt = groundSpeedKt
    }
}

/// Valor de un dataref: un número, una lista de números o datos en base64.
public enum DatarefValue: Equatable, Sendable, Decodable {
    case number(Double)
    case numbers([Double])
    case data(String)

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Double.self) {
            self = .number(number)
        } else if let numbers = try? container.decode([Double].self) {
            self = .numbers(numbers)
        } else {
            self = .data(try container.decode(String.self))
        }
    }

    public var number: Double? {
        switch self {
        case .number(let value): return value
        case .numbers(let values): return values.first
        case .data: return nil
        }
    }
}

public enum XPlaneError: Error, Equatable, Sendable {
    /// No contesta nadie en el puerto: X-Plane está cerrado, o es anterior a 12.1.1.
    case notRunning
    /// La red está en "Disable Incoming Traffic" en los ajustes de X-Plane y la API devuelve 403.
    case incomingTrafficDisabled
    /// X-Plane está abierto pero sin un vuelo cargado: todavía no hay datarefs.
    case noFlightLoaded
    case unknownDataref(String)
    case http(status: Int, code: String?)
    case unexpectedResponse(String)
    case transport(String)
}

extension XPlaneError: CustomStringConvertible {
    public var description: String {
        switch self {
        case .notRunning:
            return "X-Plane no contesta en el puerto. ¿Está abierto? La Web API necesita X-Plane 12.1.1 o más nuevo."
        case .incomingTrafficDisabled:
            return "X-Plane rechaza la conexión (403). En los ajustes de red de X-Plane, sacá la opción \"Disable Incoming Traffic\"."
        case .noFlightLoaded:
            return "X-Plane está abierto pero no hay un vuelo cargado. Empezá un vuelo y probá de nuevo."
        case .unknownDataref(let name):
            return "X-Plane no conoce el dato \(name)."
        case .http(let status, let code):
            return "X-Plane respondió con error \(status)\(code.map { " (\($0))" } ?? "")."
        case .unexpectedResponse(let detail):
            return "X-Plane respondió algo inesperado: \(detail)"
        case .transport(let detail):
            return "Error de conexión con X-Plane: \(detail)"
        }
    }
}

/// Cliente de la Web API de X-Plane 12 (REST en `http://localhost:8086`).
///
/// Referencia: https://developer.x-plane.com/article/x-plane-web-api/
public struct XPlaneWebAPI: Sendable {
    public static let defaultPort = 8086

    /// Los datos que lee para ubicar al avión en el mapa.
    public enum PositionDataref {
        public static let latitude = "sim/flightmodel/position/latitude"
        public static let longitude = "sim/flightmodel/position/longitude"
        /// Metros sobre el nivel del mar.
        public static let elevation = "sim/flightmodel/position/elevation"
        /// Rumbo verdadero en grados.
        public static let heading = "sim/flightmodel/position/psi"
        /// Metros por segundo.
        public static let groundSpeed = "sim/flightmodel/position/groundspeed"

        public static let all = [latitude, longitude, elevation, heading, groundSpeed]
    }

    public let baseURL: URL
    private let transport: HTTPTransport

    public init(port: Int = XPlaneWebAPI.defaultPort, transport: HTTPTransport = URLSessionTransport()) {
        self.baseURL = URL(string: "http://localhost:\(port)")!
        self.transport = transport
    }

    public init(baseURL: URL, transport: HTTPTransport) {
        self.baseURL = baseURL
        self.transport = transport
    }

    // MARK: - Capacidades

    /// Pregunta qué versión de X-Plane y de la API hay. X-Plane 12.1.1 a 12.1.3 no tienen
    /// este punto (devuelven 404): en ese caso se asume solo la API v1.
    public func capabilities() async throws -> Capabilities {
        let response = try await request("GET", path: "/api/capabilities")
        if response.status == 404 {
            return Capabilities(apiVersions: ["v1"], xplaneVersion: nil)
        }
        try check(response)
        struct Body: Decodable {
            struct API: Decodable { var versions: [String] }
            struct XPlane: Decodable { var version: String }
            var api: API
            var xplane: XPlane?
            enum CodingKeys: String, CodingKey {
                case api
                case xplane = "x-plane"
            }
        }
        let body: Body = try decode(response.body)
        return Capabilities(apiVersions: body.api.versions, xplaneVersion: body.xplane?.version)
    }

    // MARK: - Iniciar un vuelo

    /// Carga el avión en el aeropuerto con el combustible y la carga del plan (X-Plane 12.4+).
    /// X-Plane tarda entre 10 y 30 segundos en contestar: usá un transporte con tiempo de espera largo.
    public func startFlight(_ start: FlightStart) async throws {
        let response = try await request("POST", path: "/api/v3/flight", body: try start.body())
        try check(response)
    }

    // MARK: - Datarefs

    /// Busca los identificadores de varios datarefs por nombre. Los identificadores valen
    /// mientras X-Plane siga abierto; si se reinicia, hay que buscarlos de nuevo.
    public func datarefIDs(names: [String], version: String) async throws -> [String: Int] {
        let filters = names.map { "filter%5Bname%5D=\(Self.encodeQueryValue($0))" }.joined(separator: "&")
        let response = try await request("GET", path: "/api/\(version)/datarefs?\(filters)&fields=id,name")
        if response.status == 404 {
            // Sin vuelo cargado la lista está vacía y cualquier nombre da 404 invalid_dataref_name.
            throw XPlaneError.noFlightLoaded
        }
        try check(response)
        struct Body: Decodable {
            struct Item: Decodable { var id: Int; var name: String }
            var data: [Item]
        }
        let body: Body = try decode(response.body)
        var ids: [String: Int] = [:]
        for item in body.data { ids[item.name] = item.id }
        for name in names where ids[name] == nil {
            throw XPlaneError.unknownDataref(name)
        }
        return ids
    }

    /// Lee el valor actual de un dataref por su identificador.
    public func value(of id: Int, version: String) async throws -> DatarefValue {
        let response = try await request("GET", path: "/api/\(version)/datarefs/\(id)/value")
        try check(response)
        struct Body: Decodable { var data: DatarefValue }
        let body: Body = try decode(response.body)
        return body.data
    }

    /// Lee la posición del avión. Pasá `ids` de una llamada anterior para no buscarlos cada vez.
    public func aircraftPosition(version: String, ids: [String: Int]? = nil) async throws -> (AircraftPosition, [String: Int]) {
        let ids = try await resolvedIDs(ids, version: version)
        func read(_ name: String) async throws -> Double {
            guard let id = ids[name] else { throw XPlaneError.unknownDataref(name) }
            guard let number = try await value(of: id, version: version).number else {
                throw XPlaneError.unexpectedResponse("el dato \(name) no es un número")
            }
            return number
        }
        let position = AircraftPosition(
            latitude: try await read(PositionDataref.latitude),
            longitude: try await read(PositionDataref.longitude),
            altitudeFt: try await read(PositionDataref.elevation) * 3.28084,
            headingTrue: try await read(PositionDataref.heading),
            groundSpeedKt: try await read(PositionDataref.groundSpeed) * 1.943844
        )
        return (position, ids)
    }

    private func resolvedIDs(_ ids: [String: Int]?, version: String) async throws -> [String: Int] {
        if let ids { return ids }
        return try await datarefIDs(names: PositionDataref.all, version: version)
    }

    // MARK: - Detalles

    private func request(_ method: String, path: String, body: Data? = nil) async throws -> HTTPResponse {
        guard let url = URL(string: path, relativeTo: baseURL)?.absoluteURL else {
            throw XPlaneError.unexpectedResponse("dirección inválida \(path)")
        }
        do {
            return try await transport.send(method: method, url: url, body: body)
        } catch let error as TransportError {
            switch error {
            case .cannotConnect: throw XPlaneError.notRunning
            case .timedOut: throw XPlaneError.transport("X-Plane tardó demasiado en contestar")
            case .other(let detail): throw XPlaneError.transport(detail)
            }
        }
    }

    private func check(_ response: HTTPResponse) throws {
        switch response.status {
        case 200..<300: return
        case 403: throw XPlaneError.incomingTrafficDisabled
        default:
            struct ErrorBody: Decodable { var error_code: String? }
            let code = (try? JSONDecoder().decode(ErrorBody.self, from: response.body))?.error_code
            throw XPlaneError.http(status: response.status, code: code)
        }
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            let preview = String(decoding: data.prefix(200), as: UTF8.self)
            throw XPlaneError.unexpectedResponse(preview)
        }
    }

    /// Codifica un valor de query. Los nombres de datarefs solo tienen letras, números, "_" y "/".
    static func encodeQueryValue(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~/")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}
