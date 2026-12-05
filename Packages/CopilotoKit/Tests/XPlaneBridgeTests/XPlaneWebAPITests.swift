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

@Suite("Iniciar vuelo")
struct FlightStartTests {
    // Extracto inventado con el formato de un .acf (pesos en libras).
    let acf = """
    I
    1200 Version
    ACF
    P acf/_m_empty 9.13E4
    P acf/_m_fuel_max_tot 4.6063E4
    P acf/_m_max 1.742E5
    P acf/_tank_name/0 Left
    P acf/_tank_name/1 Center
    P acf/_tank_name/2 Right
    P acf/_tank_name/3 Sump
    P acf/_tank_rat/0 0.187000006
    P acf/_tank_rat/1 0.625999987
    P acf/_tank_rat/2 0.187000006
    P acf/_tank_rat/3 0.000000000
    P acf/_fixed_name/0 Pax fore
    P acf/_fixed_name/1 Pax mid
    P acf/_fixed_name/2 Pax aft
    P acf/_fixed_name/3 Cargo fore
    P acf/_fixed_name/4 Cargo aft
    P acf/_fixed_name/5
    """

    @Test func leeTanquesYEstaciones() {
        let a = AircraftFile.parse(acf)
        #expect(abs(a.emptyKg - 41_413) < 1)
        #expect(abs(a.maxFuelKg - 20_894) < 1)
        #expect(a.tanks.map(\.name) == ["Left", "Center", "Right"])
        #expect(abs(a.tanks[0].capacityKg - 3_907) < 2)
        #expect(a.payloadStations == ["Pax fore", "Pax mid", "Pax aft", "Cargo fore", "Cargo aft"])
    }

    @Test func combustiblePrimeroEnLasAlas() {
        let a = AircraftFile.parse(acf)
        let poco = a.fuelPerTank(totalKg: 5_000)
        #expect(abs(poco[0] - 2_500) < 0.1 && abs(poco[2] - 2_500) < 0.1 && poco[1] == 0)
        let mucho = a.fuelPerTank(totalKg: 10_000)
        #expect(abs(mucho[0] - a.tanks[0].capacityKg) < 0.1)
        #expect(abs(mucho[1] - (10_000 - 2 * a.tanks[0].capacityKg)) < 0.1)
        #expect(mucho.count == 9)
        // No pasa del máximo.
        #expect(abs(a.fuelPerTank(totalKg: 99_999).reduce(0, +) - a.maxFuelKg) < 1)
    }

    @Test func cargaRepartida() {
        let a = AircraftFile.parse(acf)
        let p = a.payloadPerStation(totalKg: 10_000, airliner: true)
        #expect(abs(p[0] - 8_000.0 / 3) < 0.1 && abs(p[3] - 1_000) < 0.1)
        #expect(abs(p.reduce(0, +) - 10_000) < 0.1)
        let chica = AircraftFile(emptyKg: 767, maxFuelKg: 145, maxWeightKg: 1_111, tanks: [],
                                 payloadStations: ["Pilot", "Copilot", "Left Rear Pax", "Right Rear Pax", "Baggage"])
        let c = chica.payloadPerStation(totalKg: 190, airliner: false)
        #expect(c[0] == 85 && c[1] == 85 && c[2] == 20 && c[4] == 0)
    }

    @Test func cuerpoJSON() throws {
        let start = FlightStart(aircraftPath: "Aircraft/Laminar Research/Boeing 737-800/b738.acf",
                                start: .ramp(airport: "XORI", ramp: "1A"), payloadKg: [100.04, 200], fuelKg: [2_500, 0, 2_500],
                                weather: .preset("vfr_few_clouds"))
        let json = String(decoding: try start.body(), as: UTF8.self)
        #expect(json.hasPrefix("{\"data\":{"))
        #expect(json.contains("\"ramp_start\":{\"airport_id\":\"XORI\",\"ramp\":\"1A\"}") || json.contains("\"ramp_start\":{\"ramp\":\"1A\",\"airport_id\":\"XORI\"}"))
        #expect(json.contains("\"payload_weight_in_kilograms\":[100,200]"))
        #expect(json.contains("\"engine_status\":{\"all_engines\":{\"running\":false}}"))
        #expect(json.contains("\"definition\":\"vfr_few_clouds\""))
        #expect(json.contains("\"use_system_time\":true"))
        #expect(!json.contains("runway_start"))
    }

    @Test func enviaAlPuntoV3() async throws {
        let fake = FakeTransport()
        fake.on("/api/v3/flight", json: #"{"error_code":"success"}"#)
        let api = XPlaneWebAPI(transport: fake)
        try await api.startFlight(FlightStart(aircraftPath: "a.acf", start: .runway(airport: "XORI", runway: "13"), payloadKg: [], fuelKg: [100]))
        #expect(fake.requested.last == "/api/v3/flight")
    }
}
