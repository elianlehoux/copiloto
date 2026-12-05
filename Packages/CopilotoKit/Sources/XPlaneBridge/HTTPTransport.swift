import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Respuesta HTTP mínima: código y cuerpo.
public struct HTTPResponse: Sendable {
    public var status: Int
    public var body: Data

    public init(status: Int, body: Data) {
        self.status = status
        self.body = body
    }
}

/// Lo único que el cliente necesita de la red. En las pruebas se reemplaza por uno falso.
public protocol HTTPTransport: Sendable {
    func send(method: String, url: URL, body: Data?) async throws -> HTTPResponse
}

/// Errores de red que interesan para explicarle al usuario qué pasa.
public enum TransportError: Error, Equatable, Sendable {
    /// No hay nada escuchando en el puerto: X-Plane cerrado o versión sin Web API.
    case cannotConnect
    case timedOut
    case other(String)
}

/// Transporte real con `URLSession`. Usa la API con callback porque funciona igual en macOS y Linux.
public final class URLSessionTransport: HTTPTransport, @unchecked Sendable {
    private let session: URLSession

    public init(timeout: TimeInterval = 3) {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeout
        config.timeoutIntervalForResource = timeout * 2
        #if !canImport(FoundationNetworking)
        config.waitsForConnectivity = false
        #endif
        session = URLSession(configuration: config)
    }

    public func send(method: String, url: URL, body: Data?) async throws -> HTTPResponse {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return try await withCheckedThrowingContinuation { continuation in
            let task = session.dataTask(with: request) { data, response, error in
                if let error {
                    continuation.resume(throwing: Self.map(error))
                    return
                }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                continuation.resume(returning: HTTPResponse(status: status, body: data ?? Data()))
            }
            task.resume()
        }
    }

    private static func map(_ error: Error) -> TransportError {
        guard let urlError = error as? URLError else { return .other(error.localizedDescription) }
        switch urlError.code {
        case .cannotConnectToHost, .cannotFindHost, .networkConnectionLost, .notConnectedToInternet:
            return .cannotConnect
        case .timedOut:
            return .timedOut
        default:
            return .other(urlError.localizedDescription)
        }
    }
}
