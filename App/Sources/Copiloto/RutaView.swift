import NavData
import RouteEngine
import SwiftUI

/// Panel para armar la ruta: desde, hasta, nivel y pistas; abajo, las alternativas para elegir.
struct RutaView: View {
    @Environment(RutaModel.self) private var ruta
    @Environment(NavegacionModel.self) private var nav
    @Environment(PruebasModel.self) private var pruebas

    var body: some View {
        @Bindable var ruta = ruta
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                formulario(ruta: ruta)
                estado
                if !ruta.opciones.isEmpty {
                    let base = ruta.opciones.first?.distanceNm ?? 0
                    ForEach(Array(ruta.opciones.enumerated()), id: \.element.id) { i, opcion in
                        TarjetaRuta(opcion: opcion, numero: i + 1, elegida: i == ruta.elegida, distanciaBase: base)
                            .onTapGesture { ruta.elegir(i, nav: nav) }
                    }
                    if let elegida = ruta.rutaElegida {
                        ComoSeLee(opcion: elegida)
                    }
                }
            }
            .padding(14)
        }
    }

    private func formulario(ruta: RutaModel) -> some View {
        @Bindable var ruta = ruta
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .bottom, spacing: 8) {
                CampoAeropuerto(titulo: "Desde", texto: $ruta.origen)
                Button { ruta.invertir() } label: {
                    Image(systemName: "arrow.left.arrow.right")
                }
                .buttonStyle(.borderless)
                .padding(.bottom, 6)
                .help("Invertir origen y destino")
                CampoAeropuerto(titulo: "Hasta", texto: $ruta.destino)
            }
            HStack {
                Text("Crucero").foregroundStyle(.secondary)
                Spacer()
                Text("FL\(ruta.nivel)")
                    .font(.body.monospacedDigit().weight(.semibold))
                Stepper("Nivel de crucero", value: $ruta.nivel, in: 50...410, step: 10)
                    .labelsHidden()
            }
            .help("Nivel de vuelo: FL350 son unos 35.000 pies. Más alto conviene en vuelos largos; abajo de FL245 se prefieren aerovías bajas.")
            if !ruta.pistasOrigen.isEmpty {
                Picker("Pista de salida", selection: $ruta.pistaSalida) {
                    Text("Cualquiera").tag(String?.none)
                    ForEach(ruta.pistasOrigen, id: \.self) { Text($0).tag(String?.some($0)) }
                }
            }
            if !ruta.pistasDestino.isEmpty {
                Picker("Pista de llegada", selection: $ruta.pistaLlegada) {
                    Text("Cualquiera").tag(String?.none)
                    ForEach(ruta.pistasDestino, id: \.self) { Text($0).tag(String?.some($0)) }
                }
            }
            Button {
                ruta.calcular(nav: nav, carpeta: pruebas.carpetaXPlane)
            } label: {
                Label("Buscar rutas", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(ruta.calculando || nav.indice == nil)
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder private var estado: some View {
        switch ruta.estado {
        case .inactivo:
            Text("Escribí el código OACI (SABE), el IATA (AEP) o el nombre de la ciudad, y buscá. El copiloto propone hasta tres rutas por aerovías con salidas y llegadas publicadas.")
                .font(.callout)
                .foregroundStyle(.secondary)
        case .calculando(let texto):
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text(texto).foregroundStyle(.secondary)
            }
        case .error(let texto):
            Label(texto, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.orange)
        case .listo:
            EmptyView()
        }
    }
}

private struct CampoAeropuerto: View {
    let titulo: String
    @Binding var texto: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(titulo).font(.caption).foregroundStyle(.secondary)
            TextField("OACI o ciudad", text: $texto)
                .textFieldStyle(.roundedBorder)
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .autocorrectionDisabled()
        }
    }
}

private struct TarjetaRuta: View {
    @Environment(RutaModel.self) private var ruta
    let opcion: RouteOption
    let numero: Int
    let elegida: Bool
    let distanciaBase: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(numero == 1 ? "Recomendada" : "Alternativa \(numero - 1)")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(elegida ? Color.accentColor : .secondary)
                Spacer()
                Text("\(Int(opcion.distanceNm.rounded())) NM")
                    .font(.callout.monospacedDigit().weight(.semibold))
            }
            Text(opcion.routeString)
                .font(.system(.callout, design: .monospaced))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                if let sid = opcion.sid {
                    Label(sid.ident, systemImage: "airplane.departure")
                }
                if let star = opcion.star {
                    Label(star.ident, systemImage: "airplane.arrival")
                }
                Label(opcion.airwayChanges == 1 ? "1 cambio" : "\(opcion.airwayChanges) cambios", systemImage: "arrow.triangle.branch")
                Spacer()
                if elegida {
                    Button { ruta.copiarRutaElegida() } label: {
                        Image(systemName: "doc.on.doc")
                    }
                    .buttonStyle(.borderless)
                    .help("Copiar la ruta (para SimBrief o el FMC)")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            let extra = Int((opcion.distanceNm - distanciaBase).rounded())
            if numero > 1, extra > 0 {
                Text("\(extra) NM más que la recomendada")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 11)
                .fill(elegida ? Color.accentColor.opacity(0.12) : Color.gray.opacity(0.08))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .strokeBorder(elegida ? Color.accentColor : Color.clear, lineWidth: 1.5)
        )
        .contentShape(RoundedRectangle(cornerRadius: 11))
    }
}

/// Explicación pieza por pieza de la ruta elegida, para aprender a leerla.
private struct ComoSeLee: View {
    let opcion: RouteOption

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Cómo se lee esta ruta", systemImage: "graduationcap")
                .font(.headline)
            ForEach(Array(RutaModel.explicacion(de: opcion).enumerated()), id: \.offset) { _, parte in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(parte.titulo)
                        .font(.system(.caption, design: .monospaced).weight(.bold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                    Text(parte.texto)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }
}
