import NavData
import NavIndex
import RouteEngine
import SwiftUI

/// Panel de la izquierda: el recorrido (de dónde, por dónde y adónde) y la ruta elegida tramo por tramo.
/// Sirve para pedirle la ruta automática o para armarla a mano, punto por punto.
struct PlanPanel: View {
    @Environment(RutaModel.self) private var ruta
    @Environment(NavegacionModel.self) private var nav
    @Environment(PruebasModel.self) private var pruebas

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                RecorridoTarjeta()
                    .marcaTutorial("aeropuertos")
                if let r = ruta.rutaElegida {
                    TramosTarjeta(ruta: r)
                        .marcaTutorial("tramos")
                }
            }
            .padding(12)
        }
        .background(Estilo.fondo)
    }
}

// MARK: Recorrido

private struct RecorridoTarjeta: View {
    @Environment(RutaModel.self) private var ruta
    @Environment(NavegacionModel.self) private var nav
    @Environment(PruebasModel.self) private var pruebas
    @State private var nuevo = ""
    @State private var sugerencias: [NavPoint] = []
    @FocusState private var agregando: Bool

    var body: some View {
        @Bindable var ruta = ruta
        VStack(alignment: .leading, spacing: 10) {
            TituloTarjeta(texto: "Tu recorrido") {
                Button { ruta.invertir() } label: { Image(systemName: "arrow.up.arrow.down") }
                    .buttonStyle(.borderless)
                    .help("Invertir: volver por el mismo camino")
            }

            Picker("Cómo se arma", selection: $ruta.manual) {
                Text("Automática").tag(false)
                Text("Manual").tag(true)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Text(ruta.manual
                 ? "Directo de punto a punto, como una navegación a la estima. Vos elegís cada punto."
                 : "Copiloto busca aerovías, salida y llegada publicadas, y pasa por tus puntos si agregás.")
                .font(Estilo.clave)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 0) {
                FilaExtremo(icono: "airplane.departure", titulo: "Desde", texto: $ruta.origen)
                ForEach(Array(ruta.puntosVia.enumerated()), id: \.offset) { i, codigo in
                    FilaPunto(numero: i + 1, codigo: codigo, total: ruta.puntosVia.count,
                              subir: { ruta.moverPuntos(desde: [i], hasta: i - 1) },
                              bajar: { ruta.moverPuntos(desde: [i], hasta: i + 2) },
                              quitar: { ruta.quitarPunto(en: i) })
                }
                agregar
                FilaExtremo(icono: "airplane.arrival", titulo: "Hasta", texto: $ruta.destino)
            }

            if !ruta.puntosVia.isEmpty {
                Button("Sacar todos los puntos", role: .destructive) { ruta.puntosVia.removeAll() }
                    .buttonStyle(.link)
                    .font(Estilo.clave)
            }

            Button {
                ruta.calcular(nav: nav, carpeta: pruebas.carpetaXPlane)
            } label: {
                Text(ruta.opciones.isEmpty ? (ruta.manual ? "Armar ruta" : "Buscar rutas") : "Volver a buscar").fontWeight(.semibold).frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(ruta.calculando || nav.indice == nil)
            .marcaTutorial("buscar")
        }
        .tarjeta()
        // La ruta se rearma sola al agregar, mover o sacar puntos, o al cambiar de modo.
        .onChange(of: ruta.puntosVia) { _, _ in ruta.recalcularAlEditar(nav: nav, carpeta: pruebas.carpetaXPlane) }
        .onChange(of: ruta.manual) { _, _ in ruta.recalcularAlEditar(nav: nav, carpeta: pruebas.carpetaXPlane) }
        // También al cambiar pista o nivel en el panel de la derecha, si ya hay una ruta.
        .onChange(of: [ruta.pistaSalida, ruta.pistaLlegada, ruta.nivelManual.map(String.init)]) { _, _ in
            if !ruta.opciones.isEmpty { ruta.recalcularAlEditar(nav: nav, carpeta: pruebas.carpetaXPlane) }
        }
    }

    /// Campo para sumar un punto, con sugerencias mientras escribís.
    private var agregar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "plus.circle.fill").foregroundStyle(Color.accentColor)
                    .frame(width: 22)
                TextField("Agregar: VIC, VOR, punto o coordenadas", text: $nuevo)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .focused($agregando)
                    .onSubmit {
                        if let propio = UserWaypoint.parse(nuevo) { sumar(propio.ident) }
                        else { sumar(sugerencias.first?.altIdent ?? sugerencias.first?.ident ?? nuevo) }
                    }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, 6)
            .background(Estilo.relleno, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            if !nuevo.isEmpty, !sugerencias.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(sugerencias) { p in
                        Button { sumar(p.altIdent ?? p.ident) } label: {
                            HStack(spacing: 6) {
                                Text(p.altIdent ?? p.ident).font(.system(.callout, design: .monospaced).weight(.semibold))
                                Text(p.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                Spacer()
                                Text(p.kind.nombre).font(.caption2).foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                            .padding(.vertical, 4)
                            .padding(.horizontal, 6)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(Estilo.relleno, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
            Toggle(isOn: Bindable(ruta).marcandoEnMapa) {
                Label(ruta.marcandoEnMapa ? "Tocá el mapa para sumar puntos" : "Marcar puntos en el mapa", systemImage: "scope")
                    .frame(maxWidth: .infinity)
            }
            .toggleStyle(.button)
            .tint(.orange)
            .help("Prendelo y cada toque en el mapa suma un punto: en un VOR, punto o aeródromo usa ese; en cualquier otro lugar, un punto propio por coordenadas.")
            Text(ruta.marcandoEnMapa
                 ? "Cada toque suma un punto. Apagalo para volver a usar el mapa normal."
                 : "Podés escribir un aeródromo (VIC), un VOR, un punto (ESKAD) o coordenadas (3235S06011W o -32.58, -60.19).")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 6)
        .task(id: nuevo) {
            let texto = nuevo
            guard texto.trimmingCharacters(in: .whitespaces).count >= 2, let indice = nav.indice else {
                sugerencias = []
                return
            }
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            let r = nav.regionVisible.center
            let centro = Coordinate(latitude: r.latitude, longitude: r.longitude)
            let encontrados = await Task.detached(priority: .userInitiated) {
                (try? indice.search(texto, near: centro, limit: 6)) ?? []
            }.value
            if !Task.isCancelled { sugerencias = encontrados.filter { $0.kind != .terminalFix } }
        }
    }

    private func sumar(_ codigo: String) {
        let c = codigo.trimmingCharacters(in: .whitespaces)
        guard !c.isEmpty else { return }
        ruta.agregarPunto(c)
        nuevo = ""
        sugerencias = []
        agregando = true
    }
}

/// Origen o destino: un campo grande con el nombre oficial abajo.
private struct FilaExtremo: View {
    @Environment(RutaModel.self) private var ruta
    @Environment(NavegacionModel.self) private var nav
    let icono: String
    let titulo: String
    @Binding var texto: String

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Image(systemName: icono)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Color.accentColor, in: Circle())
            VStack(alignment: .leading, spacing: 0) {
                Text(titulo).font(Estilo.clave).foregroundStyle(.secondary)
                TextField("OACI, ANAC o ciudad", text: $texto)
                    .textFieldStyle(.plain)
                    .font(.system(size: 20, weight: .bold))
                    .autocorrectionDisabled()
                Text(ruta.nombreAeropuerto(texto, indice: nav.indice) ?? " ")
                    .font(Estilo.clave)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Un punto intermedio, con su número, qué es y botones para moverlo o sacarlo.
private struct FilaPunto: View {
    @Environment(RutaModel.self) private var ruta
    @Environment(NavegacionModel.self) private var nav
    let numero: Int
    let codigo: String
    let total: Int
    let subir: () -> Void
    let bajar: () -> Void
    let quitar: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Text("\(numero)")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(Color.accentColor)
                .frame(width: 22, height: 22)
                .overlay(Circle().strokeBorder(Color.accentColor, lineWidth: 1.5))
            VStack(alignment: .leading, spacing: 0) {
                Text(codigo).font(.system(size: 15, weight: .semibold, design: .monospaced))
                Text(ruta.descripcionPunto(codigo, indice: nav.indice) ?? "No lo encuentro")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            Button(action: subir) { Image(systemName: "chevron.up") }
                .disabled(numero == 1)
                .help("Antes")
            Button(action: bajar) { Image(systemName: "chevron.down") }
                .disabled(numero == total)
                .help("Después")
            Button(action: quitar) { Image(systemName: "xmark") }
                .help("Sacar este punto")
        }
        .buttonStyle(.borderless)
        .padding(.vertical, 4)
    }
}

// MARK: Tramos

/// La ruta elegida tramo por tramo, como en un plan de navegación: para entenderla o copiarla a mano.
private struct TramosTarjeta: View {
    @Environment(NavegacionModel.self) private var nav
    let ruta: RouteOption
    @State private var declinacion: Double?
    @State private var verComo = false

    var body: some View {
        let tramos = ruta.legs
        VStack(alignment: .leading, spacing: 10) {
            TituloTarjeta(texto: "Tramo por tramo") {
                Button { verComo.toggle() } label: { Image(systemName: "questionmark.circle") }
                    .buttonStyle(.borderless)
                    .help("Cómo se lee")
            }
            if verComo {
                Text("Cada fila es un tramo: de qué punto a cuál, por dónde (aerovía, salida o llegada publicada, o DCT si es directo), el rumbo magnético a volar, la distancia y cuánto llevás recorrido. El rumbo usa la declinación de los VOR de la zona\(declinacion.map { String(format: " (%.0f° %@)", abs($0), $0 < 0 ? "O" : "E") } ?? "").")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                GridRow {
                    Text("Tramo"); Text("Por"); Text("Rumbo").gridColumnAlignment(.trailing)
                    Text("NM").gridColumnAlignment(.trailing); Text("Total").gridColumnAlignment(.trailing)
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                ForEach(Array(tramos.enumerated()), id: \.offset) { _, t in
                    GridRow {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(t.to.ident).font(.system(.callout, design: .monospaced).weight(.semibold))
                            Text("desde \(t.from.ident)").font(.caption2).foregroundStyle(.tertiary)
                        }
                        Text(t.via ?? "DCT")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(t.via == nil ? Estilo.chip : Color.accentColor.opacity(0.15), in: Capsule())
                            .lineLimit(1)
                        Text(Self.rumbo(t.trueCourse - (declinacion ?? 0)))
                            .font(.callout.monospacedDigit())
                        Text(String(format: "%.0f", t.distanceNm)).font(.callout.monospacedDigit())
                        Text(String(format: "%.0f", t.cumulativeNm)).font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
            HStack {
                Text("\(tramos.count) tramos")
                Spacer()
                Text(String(format: "%.0f NM en total", ruta.distanceNm))
            }
            .font(Estilo.clave)
            .foregroundStyle(.secondary)
        }
        .tarjeta()
        .task(id: ruta.id) {
            let camino = ruta.fullPath
            guard let indice = nav.indice, !camino.isEmpty else { return }
            let medio = camino[camino.count / 2].coordinate
            declinacion = await Task.detached { indice.magneticVariation(at: medio) }.value
        }
    }

    static func rumbo(_ grados: Double) -> String {
        var g = Int(grados.rounded()) % 360
        if g <= 0 { g += 360 }
        return String(format: "%03d°", g)
    }
}
