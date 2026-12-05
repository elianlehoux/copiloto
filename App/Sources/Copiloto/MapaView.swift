import MapKit
import NavData
import NavIndex
import SwiftUI

/// El mapa: aeropuertos, radioayudas, puntos y aerovías de X-Plane según el zoom,
/// la ruta de ejemplo y el avión en vivo.
struct MapaView: View {
    let capas: Capas
    @Environment(PruebasModel.self) private var pruebas
    @Environment(NavegacionModel.self) private var nav

    var body: some View {
        @Bindable var nav = nav
        Map(position: $nav.camara) {
            if capas.aerovias {
                ForEach(nav.aerovias) { tramo in
                    MapPolyline(coordinates: [tramo.fromCoordinate.cl, tramo.toCoordinate.cl])
                        .stroke(tramo.isHigh ? Color.teal.opacity(0.55) : Color.indigo.opacity(0.45),
                                style: StrokeStyle(lineWidth: 1, dash: tramo.isHigh ? [] : [4, 3]))
                }
            }
            if capas.ruta {
                MapPolyline(coordinates: RutaDemo.coordenadas, contourStyle: .geodesic)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 4, lineCap: .round))
            }
            ForEach(puntosVisibles) { punto in
                Annotation(punto.ident, coordinate: punto.coordinate.cl, anchor: .center) {
                    SimboloPunto(punto: punto, seleccionado: nav.seleccionado?.id == punto.id, conEtiqueta: muestraEtiqueta(punto))
                        .onTapGesture { nav.seleccionar(punto, centrar: false) }
                }
                .annotationTitles(.hidden)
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
        .onMapCameraChange(frequency: .onEnd) { contexto in
            nav.regionCambio(contexto.region)
        }
    }

    private var puntosVisibles: [NavPoint] {
        nav.puntos.filter { p in
            switch p.kind {
            case .airport: return capas.aeropuertos
            case .vor, .ndb, .dme: return capas.radioayudas
            case .fix, .terminalFix: return capas.puntos
            }
        }
    }

    /// Con mucho zoom, todos con nombre; con poco, solo aeropuertos y VOR.
    private func muestraEtiqueta(_ p: NavPoint) -> Bool {
        let span = max(nav.regionVisible.span.latitudeDelta, nav.regionVisible.span.longitudeDelta)
        switch p.kind {
        case .airport: return p.rank >= 3_000 || (span < 12 && p.rank >= 1_500) || span < 1.5
        case .vor: return span < 8
        case .ndb, .dme: return span < 3
        case .fix, .terminalFix: return span < 1.5
        }
    }
}

/// Símbolo de cada tipo de punto, al estilo de las cartas pero más limpio.
struct SimboloPunto: View {
    let punto: NavPoint
    let seleccionado: Bool
    let conEtiqueta: Bool

    var body: some View {
        VStack(spacing: 1) {
            simbolo
                .scaleEffect(seleccionado ? 1.5 : 1)
                .animation(.spring(duration: 0.25), value: seleccionado)
            if conEtiqueta || seleccionado {
                Text(punto.ident)
                    .font(.system(size: punto.kind == .airport ? 10 : 9, weight: punto.kind == .airport ? .semibold : .regular, design: .rounded))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 3)
                    .background(.background.opacity(0.75), in: RoundedRectangle(cornerRadius: 3))
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder private var simbolo: some View {
        switch punto.kind {
        case .airport:
            let grande = punto.rank >= 1_800
            Circle()
                .fill(grande ? Color.accentColor : Color.secondary.opacity(0.9))
                .overlay(Circle().stroke(.white, lineWidth: 1.5))
                .frame(width: grande ? 11 : 8, height: grande ? 11 : 8)
        case .vor:
            Image(systemName: "hexagon")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(Color.teal)
        case .ndb:
            Image(systemName: "circle.circle")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color.purple)
        case .dme:
            Image(systemName: "square")
                .font(.system(size: 8, weight: .bold))
                .foregroundStyle(Color.teal)
        case .fix:
            Image(systemName: "triangle")
                .font(.system(size: 7, weight: .bold))
                .foregroundStyle(Color.secondary)
        case .terminalFix:
            Image(systemName: "triangle.fill")
                .font(.system(size: 5))
                .foregroundStyle(Color.secondary.opacity(0.7))
        }
    }
}

extension Coordinate {
    var cl: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: latitude, longitude: longitude) }
}
