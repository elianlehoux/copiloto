import NavData
import NavIndex
import SwiftUI

/// Ficha del lugar elegido en el mapa o en el buscador.
struct DetalleLugarView: View {
    @Environment(NavegacionModel.self) private var nav
    @Environment(RutaModel.self) private var ruta
    @AppStorage("unidadDistancia") private var unidad: UnidadDistancia = .metros

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let punto = nav.seleccionado {
                    encabezado(punto)
                    if let apt = nav.aeropuerto {
                        fichaAeropuerto(apt)
                    } else {
                        fichaPunto(punto)
                    }
                } else {
                    vacio
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(Estilo.fondo)
    }

    private var vacio: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Elegí un lugar", systemImage: "mappin.and.ellipse").font(.headline)
            Text("Buscá un aeropuerto arriba del mapa (por ejemplo SABE o «Córdoba») o tocá un punto del mapa para ver sus pistas, puestos y frecuencias.")
                .font(.callout)
                .foregroundStyle(.secondary)
            estadoIndice.padding(.top, 8)
        }
    }

    @ViewBuilder private var estadoIndice: some View {
        switch nav.estado {
        case .sinCarpeta:
            Label("Falta elegir la carpeta de X-Plane (pestaña Pruebas).", systemImage: "folder.badge.questionmark")
                .font(.caption).foregroundStyle(.orange)
        case .armando(let paso):
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text("Preparando datos: \(paso)").font(.caption).foregroundStyle(.secondary)
            }
        case .listo(let resumen):
            Label(resumen, systemImage: "checkmark.circle").font(.caption).foregroundStyle(.secondary)
        case .error(let mensaje):
            Label(mensaje, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.red)
        }
    }

    private func encabezado(_ p: NavPoint) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(p.kind.nombre.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
                Spacer()
                Button { nav.limpiarSeleccion() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.borderless)
                    .help("Cerrar")
            }
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(p.ident).font(.title.weight(.bold)).monospaced()
                if let iata = p.altIdent ?? nav.aeropuerto?.iata { Text(iata).font(.title3).foregroundStyle(.secondary) }
            }
            if !p.name.isEmpty, p.name != p.ident {
                Text(p.name).font(.headline)
            }
            Text(String(format: "%@ · %@", Self.formatoLat(p.coordinate.latitude), Self.formatoLon(p.coordinate.longitude)))
                .font(.caption).monospaced().foregroundStyle(.secondary)
            if p.kind == .airport {
                HStack {
                    Button { ruta.salirDe(p.ident) } label: {
                        Label("Salir de acá", systemImage: "airplane.departure")
                    }
                    Button { ruta.llegarA(p.ident) } label: {
                        Label("Llegar acá", systemImage: "airplane.arrival")
                    }
                }
                .controlSize(.small)
                .padding(.top, 6)
            }
            if [.airport, .vor, .ndb, .fix].contains(p.kind) {
                Button { ruta.pasarPor(p.altIdent ?? p.ident) } label: {
                    Label("Pasar por acá", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                }
                .controlSize(.small)
                .padding(.top, 6)
            }
        }
    }

    private func fichaPunto(_ p: NavPoint) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if let detalle = p.detail {
                switch p.kind {
                case .vor, .dme: dato("Frecuencia", "\(detalle) MHz")
                case .ndb: dato("Frecuencia", "\(detalle) kHz")
                case .terminalFix: dato("Aeropuerto", detalle)
                default: EmptyView()
                }
            }
            if !p.region.isEmpty { dato("Región OACI", p.region) }
            Text(explicacion(p.kind))
                .font(.callout)
                .foregroundStyle(.secondary)
                .padding(.top, 4)
        }
    }

    private func explicacion(_ kind: NavPoint.Kind) -> String {
        switch kind {
        case .vor: return "Un VOR es una radioayuda que indica en qué dirección estás respecto de ella. Muchas rutas pasan por VOR."
        case .ndb: return "Un NDB es una radioayuda más antigua: el avión sabe hacia dónde está, pero no a qué radial."
        case .dme: return "Un DME indica a qué distancia estás de él, en millas náuticas."
        case .fix: return "Un punto en ruta es una posición con nombre de cinco letras. Los planes de vuelo van de punto en punto por aerovías."
        case .terminalFix: return "Este punto se usa en las salidas, llegadas o aproximaciones de un aeropuerto."
        case .airport: return ""
        }
    }

    @ViewBuilder private func fichaAeropuerto(_ a: Airport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let ciudad = a.city { dato("Ciudad", [ciudad, a.state].compactMap { $0 }.joined(separator: ", ")) }
            dato("Elevación", "\(a.elevationFt.formatted()) ft (\(Int((Double(a.elevationFt) * 0.3048).rounded()).formatted()) m)")
            if let ta = a.transitionAltitudeFt { dato("Altitud de transición", "\(ta.formatted()) ft") }
        }

        if !a.runways.isEmpty {
            seccion("Pistas") {
                ForEach(Array(a.runways.enumerated()), id: \.offset) { _, r in
                    HStack {
                        Text(r.name).font(.callout.weight(.semibold)).monospaced()
                        Spacer()
                        Text(unidad.texto(metros: r.lengthM) + " × " + unidad.texto(metros: r.widthM))
                            .font(.callout).monospacedDigit()
                        if !r.isPaved {
                            Text(r.isWater ? "agua" : "sin pavimentar").font(.caption2).foregroundStyle(.orange)
                        }
                    }
                }
                if let largo = a.runways.map(\.lengthM).max() {
                    Text(largo >= 1_800
                         ? "Alcanza para un 737-800 en condiciones normales."
                         : "Corta para un 737-800: mejor un avión chico.")
                        .font(.caption)
                        .foregroundStyle(largo >= 1_800 ? Color.secondary : Color.orange)
                }
            }
        }

        if !a.frequencies.isEmpty {
            seccion("Frecuencias") {
                ForEach(Array(a.frequencies.enumerated()), id: \.offset) { _, f in
                    HStack {
                        Text(f.kind.spanishName).font(.callout)
                        Spacer()
                        Text(f.mhzText).font(.callout).monospacedDigit()
                    }
                }
            }
        }

        let paraJets = a.ramps.filter { $0.acceptsJets && !$0.name.isEmpty }
        if !a.ramps.isEmpty {
            seccion("Puestos de estacionamiento") {
                Text("\(a.ramps.count) en total, \(paraJets.count) para jets como el 737.")
                    .font(.callout)
                if !paraJets.isEmpty {
                    Text(paraJets.prefix(24).map(\.name).joined(separator: " · "))
                        .font(.caption).monospaced()
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func seccion<C: View>(_ titulo: String, @ViewBuilder _ contenido: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(titulo).font(Estilo.titulo)
            contenido()
        }
        .tarjeta()
    }

    private func dato(_ nombre: String, _ valor: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(nombre).font(.callout).foregroundStyle(.secondary)
            Spacer()
            Text(valor).font(.callout).multilineTextAlignment(.trailing)
        }
    }

    static func formatoLat(_ v: Double) -> String { grados(abs(v), v < 0 ? "S" : "N") }
    static func formatoLon(_ v: Double) -> String { grados(abs(v), v < 0 ? "O" : "E") }

    private static func grados(_ v: Double, _ hemisferio: String) -> String {
        let g = Int(v)
        let m = (v - Double(g)) * 60
        return String(format: "%d°%05.2f' %@", g, m, hemisferio)
    }
}

/// Unidad para largos de pista: metros por defecto (Elian usa kilos y metros), pies como en las cartas.
enum UnidadDistancia: String, CaseIterable, Identifiable {
    case metros, pies

    var id: String { rawValue }

    func texto(metros valor: Double) -> String {
        switch self {
        case .metros: return "\(Int(valor.rounded()).formatted()) m"
        case .pies: return "\(Int((valor / 0.3048).rounded()).formatted()) ft"
        }
    }
}
