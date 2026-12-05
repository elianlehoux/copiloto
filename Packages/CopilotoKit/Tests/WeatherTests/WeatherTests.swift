import Foundation
import Testing
@testable import Weather

/// Respuesta con el formato de aviationweather.gov y valores inventados.
let respuestaDePrueba = """
[{"icaoId":"XORI","obsTime":1796454000,"wdir":"VRB","wspd":2,"visib":"6+","altim":1016,"temp":20,"dewp":12,
  "rawOb":"METAR XORI 050700Z VRB02KT CAVOK 20/12 Q1016 NOSIG","cover":"CAVOK","clouds":[],"fltCat":"VFR"},
 {"icaoId":"XDES","obsTime":1796454000,"wdir":10,"wspd":18,"wgst":28,"visib":4.5,"altim":1009.6,"temp":18.3,"dewp":8,
  "rawOb":"METAR XDES 050700Z 01018G28KT 7000 BKN012 18/08 Q1010","cover":"BKN","clouds":[{"cover":"BKN","base":1200}],"fltCat":"MVFR"},
 {"icaoId":"XROT"}]
""".data(using: .utf8)!

@Suite("Clima")
struct WeatherTests {
    @Test func leeMetar() throws {
        let metars = try MetarDecoder.decode(respuestaDePrueba)
        #expect(metars.count == 2)  // el tercero no tiene texto: se descarta
        let ori = metars[0]
        #expect(ori.windDirection == nil && ori.windSpeedKt == 2 && ori.isCalm)
        #expect(ori.visibility == "6+")
        #expect(ori.summary == "viento variable a 2 kt, CAVOK (cielo y visibilidad OK), 20 °C, QNH 1016")
        let des = metars[1]
        #expect(des.windDirection == 10 && des.windSpeedKt == 18 && des.gustKt == 28)
        #expect(des.visibility == "4.5")
        #expect(des.clouds == [Metar.Cloud(cover: "BKN", baseFt: 1200)])
        #expect(des.windText == "viento de 010° a 18 kt con ráfagas de 28")
        #expect(des.summary.contains("techo BKN a 1200 ft"))
    }

    @Test func cacheDeDiezMinutos() async throws {
        actor Contador { var n = 0; func sumar() { n += 1 } }
        let contador = Contador()
        let client = WeatherClient { url in
            await contador.sumar()
            #expect(url.absoluteString.contains("ids="))
            return respuestaDePrueba
        }
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        let a = try await client.metars(for: ["xori", "XDES"], now: t0)
        #expect(a.keys.sorted() == ["XDES", "XORI"])
        _ = try await client.metars(for: ["XORI"], now: t0.addingTimeInterval(300))
        #expect(await contador.n == 1)
        _ = try await client.metars(for: ["XORI"], now: t0.addingTimeInterval(700))
        #expect(await contador.n == 2)
    }
}

@Suite("Viento en altura")
struct WindsAloftTests {
    @Test func niveles() {
        #expect(PressureLevel.nearest(toFeet: 34_000) == 250)
        #expect(PressureLevel.nearest(toFeet: 36_000) == 250)
        #expect(PressureLevel.nearest(toFeet: 39_000) == 200)
        #expect(PressureLevel.nearest(toFeet: 8_000) == 700)
    }

    @Test func leeVariosPuntosYUnoSolo() throws {
        let varios = """
        [{"latitude":-33.7,"longitude":-59.7,"hourly":{"time":["2026-12-05T07:00"],"wind_speed_250hPa":[35.6],"wind_direction_250hPa":[280],"temperature_250hPa":[-48.5]}},
         {"latitude":-32.3,"longitude":-61.9,"hourly":{"time":["2026-12-05T07:00"],"wind_speed_250hPa":[30.0],"wind_direction_250hPa":[300],"temperature_250hPa":[null]}}]
        """.data(using: .utf8)!
        let w = try WindsAloftClient.decode(varios, level: 250)
        #expect(w.count == 2)
        #expect(w[0].speedKt == 35.6 && w[0].directionDeg == 280 && w[0].temperatureC == -48.5)
        #expect(w[1].temperatureC == nil)
        let uno = """
        {"latitude":-33.7,"longitude":-59.7,"hourly":{"time":["2026-12-05T07:00"],"wind_speed_700hPa":[12],"wind_direction_700hPa":[90]}}
        """.data(using: .utf8)!
        #expect(try WindsAloftClient.decode(uno, level: 700).first?.speedKt == 12)
    }
}
