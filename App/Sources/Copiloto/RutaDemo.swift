import CoreLocation
import MapKit

/// Ruta de ejemplo para la prueba del mapa: Aeroparque (SABE) a Córdoba (SACO).
/// Es solo una línea entre los dos aeropuertos; la ruta real la arma el motor en la fase 2.
enum RutaDemo {
    struct Aeropuerto: Identifiable {
        let codigo: String
        let nombre: String
        let coordenada: CLLocationCoordinate2D
        var id: String { codigo }
    }

    static var aeropuertos: [Aeropuerto] { [
        Aeropuerto(codigo: "SABE", nombre: "Aeroparque Jorge Newbery", coordenada: .init(latitude: -34.5592, longitude: -58.4156)),
        Aeropuerto(codigo: "SACO", nombre: "Córdoba Ing. Taravella", coordenada: .init(latitude: -31.3236, longitude: -64.2080)),
    ] }

    static var coordenadas: [CLLocationCoordinate2D] { aeropuertos.map(\.coordenada) }

    /// Zona que muestra el mapa al abrir.
    static var region: MKCoordinateRegion {
        MKCoordinateRegion(
            center: .init(latitude: -32.9, longitude: -61.3),
            span: .init(latitudeDelta: 5.5, longitudeDelta: 8.5)
        )
    }

    /// Caja alrededor de la ruta para mostrar los puntos cercanos.
    static let latitudes = -35.5 ... -30.3
    static let longitudes = -65.3 ... -57.4
}
