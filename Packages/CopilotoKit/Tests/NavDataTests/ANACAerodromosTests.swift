import Foundation
import Testing
@testable import NavData

@Suite("Aeródromos de la ANAC")
struct ANACAerodromosTests {
    @Test func nombresConMayusculasYMinusculas() {
        #expect(ANACAerodromos.nombreLindo("PARANÁ/GRAL. URQUIZA") == "Paraná/Gral. Urquiza")
        #expect(ANACAerodromos.nombreLindo("ROSARIO/ISLAS MALVINAS") == "Rosario/Islas Malvinas")
        #expect(ANACAerodromos.nombreLindo("SAN MIGUEL DE TUCUMÁN") == "San Miguel de Tucumán")
        #expect(ANACAerodromos.nombreLindo("VICTORIA") == "Victoria")
    }

    @Test func emparejaPorOACIYPorCercania() {
        let victoria = Airport(ident: "SA1W", name: "VICTORIA", kind: .land, elevationFt: 40,
                               datum: Coordinate(latitude: -32.5654, longitude: -60.2045))
        let parana = Airport(ident: "SAAP", name: "General Urquiza", kind: .land, elevationFt: 243, icao: "SAAP",
                             datum: Coordinate(latitude: -31.79, longitude: -60.48))
        let lejos = Airport(ident: "SA99", name: "En el medio del campo", kind: .land, elevationFt: 0,
                            datum: Coordinate(latitude: -33.9, longitude: -66.9))
        let m = ANACAerodromos.emparejar([victoria, parana, lejos])
        #expect(m["SA1W"]?.local == "VIC")
        #expect(m["SA1W"]?.nombre == "Victoria")
        #expect(m["SAAP"]?.local == "PAR")
        #expect(m["SAAP"]?.nombre == "Paraná/Gral. Urquiza")
        #expect(m["SA99"] == nil)
    }
}
