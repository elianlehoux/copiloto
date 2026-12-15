import Foundation

/// Lista oficial de aeródromos y helipuertos de la ANAC, para mostrar los de Argentina con su
/// denominación ("Paraná/Gral. Urquiza") y su designador local ("PAR", "VIC") en vez de los
/// códigos y nombres que trae X-Plane ("SA1W", "VICTORIA").
public enum ANACAerodromos {
    public struct Aerodromo: Hashable, Sendable {
        /// Designador local de la ANAC ("VIC").
        public var local: String
        public var oaci: String?
        public var helipuerto: Bool
        /// Denominación oficial, con mayúsculas y minúsculas ("Paraná/Gral. Urquiza").
        public var nombre: String
        public var coordinate: Coordinate
    }

    public static let todos: [Aerodromo] = datos.split(separator: "\n").compactMap { linea in
        let c = linea.split(separator: ";", omittingEmptySubsequences: false).map(String.init)
        guard c.count == 6, let lat = Double(c[4]), let lon = Double(c[5]), !c[0].isEmpty else { return nil }
        return Aerodromo(local: c[0], oaci: c[1].isEmpty ? nil : c[1], helipuerto: c[2] == "H",
                         nombre: nombreLindo(c[3]), coordinate: Coordinate(latitude: lat, longitude: lon))
    }

    /// Distancia máxima entre el aeródromo de X-Plane y el de la ANAC para considerarlos el mismo.
    static let radioNm = 3.0

    /// Para cada aeropuerto de X-Plane en Argentina, su aeródromo de la ANAC (por OACI, o el más cercano).
    /// Cada aeródromo de la ANAC se asigna a un solo aeropuerto de X-Plane, el más cercano.
    public static func emparejar(_ airports: [Airport]) -> [String: Aerodromo] {
        let porOACI = Dictionary(todos.compactMap { a in a.oaci.map { ($0, a) } }, uniquingKeysWith: { a, _ in a })
        var result: [String: Aerodromo] = [:]
        var usados = Set<String>()
        var candidatos: [(distancia: Double, ident: String, aerodromo: Aerodromo)] = []

        for apt in airports {
            guard let c = apt.coordinate, c.latitude < -21, c.latitude > -56, c.longitude > -75, c.longitude < -53 else { continue }
            if let a = porOACI[apt.icao ?? apt.ident] {
                result[apt.ident] = a
                usados.insert(a.local)
                continue
            }
            // Con OACI propio que la ANAC no tiene, es otro aeródromo: no se empareja por cercanía.
            if let icao = apt.icao, icao.count == 4, icao.hasPrefix("SA") || icao.hasPrefix("X") { continue }
            let helipuerto = apt.kind == .heliport
            for a in todos where a.helipuerto == helipuerto {
                guard abs(a.coordinate.latitude - c.latitude) < 0.06 else { continue }
                let d = Geo.distanceNm(a.coordinate, c)
                // Muy cerca alcanza; un poco más lejos, el nombre tiene que parecerse.
                if d <= 0.5 || (d <= radioNm && compartenPalabra(a.nombre, apt.name)) {
                    candidatos.append((d, apt.ident, a))
                }
            }
        }
        for cand in candidatos.sorted(by: { $0.distancia < $1.distancia }) {
            guard result[cand.ident] == nil, !usados.contains(cand.aerodromo.local) else { continue }
            result[cand.ident] = cand.aerodromo
            usados.insert(cand.aerodromo.local)
        }
        return result
    }

    /// Palabras de 4 letras o más, sin acentos ni mayúsculas.
    static func palabras(_ texto: String) -> Set<String> {
        let plano = texto.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        return Set(plano.split { !$0.isLetter }.map(String.init).filter { $0.count >= 4 && !genericas.contains($0) })
    }

    private static let genericas: Set<String> = ["aeroclub", "aerodromo", "aeropuerto", "club", "estancia", "fumigaciones",
                                                 "internacional", "intl", "airport", "airfield", "helipuerto", "heliport"]

    static func compartenPalabra(_ a: String, _ b: String) -> Bool {
        !palabras(a).isDisjoint(with: palabras(b))
    }

    private static let minusculas: Set<String> = ["de", "del", "la", "las", "los", "el", "y", "en", "a"]

    /// "PARANÁ/GRAL. URQUIZA" → "Paraná/Gral. Urquiza".
    static func nombreLindo(_ texto: String) -> String {
        var result = ""
        var palabra = ""
        var primera = true
        func cerrar() {
            guard !palabra.isEmpty else { return }
            let baja = palabra.lowercased()
            if !primera, minusculas.contains(baja) {
                result += baja
            } else if baja.count <= 3, !baja.contains("."), baja.rangeOfCharacter(from: .decimalDigits) != nil {
                result += palabra
            } else {
                result += baja.prefix(1).uppercased() + baja.dropFirst()
            }
            primera = false
            palabra = ""
        }
        for ch in texto {
            if ch.isLetter || ch.isNumber || ch == "." || ch == "'" {
                palabra.append(ch)
            } else {
                cerrar()
                if ch == "/" || ch == "(" || ch == "-" { primera = true }
                result.append(ch)
            }
        }
        cerrar()
        return result
    }
}
