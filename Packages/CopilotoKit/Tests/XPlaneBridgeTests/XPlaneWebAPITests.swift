import Foundation
import Testing
@testable import XPlaneBridge

/// Transporte falso: responde según la ruta pedida y anota lo que se pidió.
final class FakeTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var routes: [String: HTTPResponse] = [:]
    private var failure: TransportError?
    private(set) var requested: [String] = []

    init(failure: TransportError? = nil) { self.failure = failure }

    func on(_ pathAndQuery: String, status: Int = 200, json: String) {
        lock.withLock { routes[pathAndQuery] = HTTPResponse(status: status, body: Data(json.utf8)) }
    }

    func send(method: String, url: URL, body: Data?) async throws -> HTTPResponse {
        let key = url.path + (url.query.map { "?\($0)" } ?? "")
        let response: HTTPResponse? = lock.withLock {
            requested.append(key)
            return routes[key]
        }
        if let failure { throw failure }
        return response ?? HTTPResponse(status: 404, body: Data(#"{"error_code":"not_found"}"#.utf8))
    }
}

@Suite("Web API de X-Plane")
struct XPlaneWebAPITests {
    @Test func leeCapacidades() async throws {
        let fake = FakeTransport()
        fake.on("/api/capabilities", json: #"{"api":{"versions":["v1","v2","v3"]},"x-plane":{"version":"12.4.0"}}"#)
        let caps = try await XPlaneWebAPI(transport: fake).capabilities()
        #expect(caps.xplaneVersion == "12.4.0")
        #expect(caps.bestVersion == "v3")
        #expect(caps.canStartFlights)
    }

    @Test func versionViejaSinCapacidades() async throws {
        let caps = try await XPlaneWebAPI(transport: FakeTransport()).capabilities()
        #expect(caps.apiVersions == ["v1"])
        #expect(caps.xplaneVersion == nil)
        #expect(!caps.canStartFlights)
    }

    @Test func xplaneCerrado() async {
        let api = XPlaneWebAPI(transport: FakeTransport(failure: .cannotConnect))
        await #expect(throws: XPlaneError.notRunning) { try await api.capabilities() }
    }

    @Test func traficoEntranteDesactivado() async {
        let fake = FakeTransport()
        fake.on("/api/capabilities", status: 403, json: "{}")
        await #expect(throws: XPlaneError.incomingTrafficDisabled) { try await XPlaneWebAPI(transport: fake).capabilities() }
    }

    @Test func sinVueloCargado() async {
        let api = XPlaneWebAPI(transport: FakeTransport())
        await #expect(throws: XPlaneError.noFlightLoaded) {
            try await api.datarefIDs(names: ["sim/flightmodel/position/latitude"], version: "v3")
        }
    }

    @Test func leePosicionDelAvion() async throws {
        let fake = FakeTransport()
        let names = XPlaneWebAPI.PositionDataref.all
        let query = names.map { "filter%5Bname%5D=\($0)" }.joined(separator: "&") + "&fields=id,name"
        let items = names.enumerated().map { #"{"id":\#($0.offset + 100),"name":"\#($0.element)"}"# }.joined(separator: ",")
        fake.on("/api/v3/datarefs?\(query)", json: #"{"data":[\#(items)]}"#)
        fake.on("/api/v3/datarefs/100/value", json: #"{"data":-34.5592}"#)
        fake.on("/api/v3/datarefs/101/value", json: #"{"data":-58.4156}"#)
        fake.on("/api/v3/datarefs/102/value", json: #"{"data":5.0}"#)
        fake.on("/api/v3/datarefs/103/value", json: #"{"data":130.0}"#)
        fake.on("/api/v3/datarefs/104/value", json: #"{"data":[10.0]}"#)

        let (position, ids) = try await XPlaneWebAPI(transport: fake).aircraftPosition(version: "v3")
        #expect(position.latitude == -34.5592)
        #expect(position.longitude == -58.4156)
        #expect(abs(position.altitudeFt - 16.4042) < 0.001)
        #expect(position.headingTrue == 130)
        #expect(abs(position.groundSpeedKt - 19.43844) < 0.001)
        #expect(ids.count == 5)

        // Con los identificadores guardados, no vuelve a buscarlos.
        let before = fake.requested.count
        _ = try await XPlaneWebAPI(transport: fake).aircraftPosition(version: "v3", ids: ids)
        #expect(fake.requested.count == before + 5)
    }

    @Test func valoresDeDatarefs() throws {
        struct Body: Decodable { var data: DatarefValue }
        let decode = { (json: String) in try JSONDecoder().decode(Body.self, from: Data(json.utf8)).data }
        #expect(try decode(#"{"data":1.5}"#) == .number(1.5))
        #expect(try decode(#"{"data":[0,1,2]}"#) == .numbers([0, 1, 2]))
        #expect(try decode(#"{"data":"aGVsbG8="}"#) == .data("aGVsbG8="))
    }
}
