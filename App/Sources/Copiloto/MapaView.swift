import MapKit
import NavData
import NavIndex
import SwiftUI

/// El mapa: aeropuertos, radioayudas, puntos y aerovías de X-Plane según el zoom,
/// la ruta de ejemplo y el avión en vivo.
struct MapaView: View {
    let capas: Capas
    @Environment(PruebasModel.self) private var pruebas
    @Environment(EnVivoModel.self) private var enVivo
    @Environment(NavegacionModel.self) private var nav
    @Environment(RutaModel.self) private var ruta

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
                // Alternativas en gris punteado y la elegida encima, con sus puntos.
                ForEach(Array(ruta.opciones.enumerated()), id: \.element.id) { i, opcion in
                    if i != ruta.elegida {
                        MapPolyline(coordinates: opcion.fullPath.map(\.coordinate.cl), contourStyle: .geodesic)
                            .stroke(Color.gray.opacity(0.75), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round, dash: [7, 5]))
                    }
                }
                if let elegida = ruta.rutaElegida {
                    let puntos = elegida.fullPath
                    MapPolyline(coordinates: puntos.map(\.coordinate.cl), contourStyle: .geodesic)
                        .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                    ForEach(Array(puntos.enumerated()), id: \.offset) { i, wp in
                        Annotation(wp.ident, coordinate: wp.coordinate.cl, anchor: .center) {
                            PuntoDeRuta(ident: wp.ident, extremo: i == 0 || i == puntos.count - 1)
                        }
                        .annotationTitles(.hidden)
                    }
                }
            }
            if let apt = nav.aeropuerto {
                // Pistas del aeropuerto elegido, con su número en cada cabecera.
                ForEach(Array(apt.runways.enumerated()), id: \.offset) { _, pista in
                    MapPolyline(coordinates: pista.ends.map(\.coordinate.cl))
                        .stroke(Color(white: 0.28), style: StrokeStyle(lineWidth: 8, lineCap: .butt))
                    MapPolyline(coordinates: pista.ends.map(\.coordinate.cl))
                        .stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 1, dash: [6, 6]))
                }
                ForEach(apt.runways.flatMap(\.ends), id: \.ident) { cabecera in
                    Annotation(cabecera.ident, coordinate: cabecera.coordinate.cl, anchor: .center) {
                        Text(cabecera.ident)
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 1)
                            .background(Color(white: 0.2), in: Capsule())
                    }
                    .annotationTitles(.hidden)
                }
            }
            ForEach(puntosVisibles) { punto in
                Annotation(punto.ident, coordinate: punto.coordinate.cl, anchor: .center) {
                    SimboloPunto(punto: punto, seleccionado: nav.seleccionado?.id == punto.id, conEtiqueta: muestraEtiqueta(punto))
                        .onTapGesture { nav.seleccionar(punto, centrar: false) }
                }
                .annotationTitles(.hidden)
            }
            if capas.avion, let posicion = enVivo.posicion ?? pruebas.posicion {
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
        // Con una ruta en pantalla y el mapa lejos, los puntos sueltos tapan la ruta: se esconden.
        let span = max(nav.regionVisible.span.latitudeDelta, nav.regionVisible.span.longitudeDelta)
        let despejar = capas.ruta && ruta.rutaElegida != nil && span >= 2
        return nav.puntos.filter { p in
            switch p.kind {
            case .airport: return capas.aeropuertos
            case .vor, .ndb, .dme: return capas.radioayudas
            case .fix, .terminalFix: return capas.puntos && !despejar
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

/// Punto de la ruta elegida: círculo con el nombre al lado.
struct PuntoDeRuta: View {
    let ident: String
    let extremo: Bool

    var body: some View {
        let lado: CGFloat = extremo ? 12 : 9
        Circle()
            .fill(extremo ? Color.accentColor : Color.white)
            .overlay(Circle().stroke(Color.accentColor, lineWidth: 2))
            .frame(width: lado, height: lado)
            .overlay(alignment: .leading) {
                Text(ident)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.accentColor, in: Capsule())
                    .fixedSize()
                    .offset(x: lado + 4)
            }
    }
}
