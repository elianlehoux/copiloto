import MapKit
import SwiftUI

/// El mapa con la ruta de ejemplo, los puntos de X-Plane cercanos y el avión en vivo.
struct MapaView: View {
    let capas: Capas
    @Environment(PruebasModel.self) private var pruebas
    @State private var camara: MapCameraPosition = .region(RutaDemo.region)

    var body: some View {
        Map(position: $camara) {
            if capas.puntos {
                ForEach(pruebas.puntosCercanos) { punto in
                    Annotation(punto.ident, coordinate: punto.coordenada, anchor: .center) {
                        Circle()
                            .fill(Color.secondary.opacity(0.8))
                            .frame(width: 5, height: 5)
                    }
                    .annotationTitles(.hidden)
                }
            }
            if capas.ruta {
                MapPolyline(coordinates: RutaDemo.coordenadas, contourStyle: .geodesic)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                ForEach(RutaDemo.aeropuertos) { aeropuerto in
                    Annotation(aeropuerto.codigo, coordinate: aeropuerto.coordenada, anchor: .center) {
                        Image(systemName: "airplane.circle.fill")
                            .font(.title2)
                            .foregroundStyle(.white, Color.accentColor)
                    }
                }
            }
            if capas.avion, let posicion = pruebas.posicion {
                Annotation("Tu avión", coordinate: .init(latitude: posicion.latitude, longitude: posicion.longitude), anchor: .center) {
                    Image(systemName: "airplane")
                        .font(.title)
                        .foregroundStyle(.orange)
                        .rotationEffect(.degrees(posicion.headingTrue - 90))
                        .shadow(radius: 2)
                }
            }
        }
        .mapStyle(capas.relieve
                  ? .hybrid(elevation: .realistic)
                  : .standard(elevation: .realistic, pointsOfInterest: .excludingAll))
        .mapControls {
            MapCompass()
            MapScaleView()
            MapZoomStepper()
        }
    }
}
