import AppKit
import NavData
import PlanEngine
import RouteEngine
import SwiftUI
import Weather

/// Panel para armar la ruta: desde, hasta, nivel y pistas; abajo, las alternativas para elegir.
struct RutaView: View {
    @Environment(RutaModel.self) private var ruta
    @Environment(NavegacionModel.self) private var nav
    @Environment(PruebasModel.self) private var pruebas
    @AppStorage("unidadPeso") private var unidadPeso: UnidadPeso = .kg

    private func paso(_ ruta: RutaModel) -> Double { ruta.avion.category == .jet ? 100 : 5 }

    private func tarjetaGuia(_ plan: FlightPlanResult) -> some View {
        let unidad = unidadPeso
        let secciones = ruta.guia { kg in
            "\(Peso.texto(kg: kg, unidad: unidad)) · \(Peso.equivalente(kg: kg, unidad: unidad))"
        }
        return TarjetaGuia(secciones: secciones, avion: plan.aircraft.nombreCorto)
            .id("\(ruta.rutaElegida?.id ?? "")|\(plan.aircraft.id)")
    }

    /// Para capturas de prueba sin tocar la pantalla: COPILOTO_VER=clima|procedimientos|cargar|guia baja hasta esa tarjeta.
    private static let verAlAbrir = ProcessInfo.processInfo.environment["COPILOTO_VER"]

    var body: some View {
        ScrollViewReader { lector in
            contenido
                .onChange(of: ruta.opciones.count) { _, n in
                    guard n > 0, let destino = Self.verAlAbrir else { return }
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(600))
                        withAnimation { lector.scrollTo(destino, anchor: .top) }
                    }
                }
        }
    }

    private var contenido: some View {
        @Bindable var ruta = ruta
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                formulario(ruta: ruta)
                estado
                if !ruta.opciones.isEmpty {
                    let base = ruta.opciones.first?.distanceNm ?? 0
                    ForEach(Array(ruta.opciones.enumerated()), id: \.element.id) { i, opcion in
                        TarjetaRuta(opcion: opcion, numero: i + 1, elegida: i == ruta.elegida, distanciaBase: base)
                            .onTapGesture { ruta.elegir(i, nav: nav) }
                    }
                    TarjetaClima().id("clima")
                    if let plan = ruta.plan {
                        TarjetaPlan(plan: plan, llegada: ruta.llegada)
                        if let elegida = ruta.rutaElegida, !elegida.departurePoints.isEmpty || !elegida.arrivalPoints.isEmpty {
                            TarjetaProcedimientos(opcion: elegida).id("procedimientos")
                        }
                        TarjetaCargar(avion: plan.aircraft).id("cargar")
                        Color.clear.frame(height: 0).id("guia")
                        tarjetaGuia(plan)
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
            Picker("Avión", selection: Binding(get: { ruta.avion.id }, set: { id in
                if let a = AircraftProfile.named(id) { ruta.avion = a }
            })) {
                ForEach(AircraftProfile.builtIn) { Text($0.nombreCorto).tag($0.id) }
            }
            .pickerStyle(.segmented)
            .help("Los aviones que trae X-Plane 12")
            HStack {
                Text("Crucero").foregroundStyle(.secondary)
                Spacer()
                if let manual = ruta.nivelManual {
                    Text("FL\(manual)")
                        .font(.body.monospacedDigit().weight(.semibold))
                    Stepper("Nivel de crucero", value: Binding(get: { manual }, set: { ruta.nivelManual = $0 }),
                            in: 30...(ruta.avion.ceilingFt / 100), step: 10)
                        .labelsHidden()
                    Button("Auto") { ruta.nivelManual = nil }
                        .controlSize(.small)
                } else {
                    Text(ruta.plan.map { "Auto · FL\($0.cruiseFL)" } ?? "Automático")
                        .font(.body.monospacedDigit().weight(.semibold))
                    Button("Elegir") { ruta.nivelManual = ruta.plan?.cruiseFL ?? ruta.nivelParaRuta }
                        .controlSize(.small)
                }
            }
            .help("Nivel de vuelo: FL350 son unos 35.000 pies. En automático el copiloto elige el más alto que conviene según la distancia, el avión y la regla semicircular (hacia el este impares, hacia el oeste pares).")
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text("Carga").foregroundStyle(.secondary)
                    Spacer()
                    Text(Peso.texto(kg: ruta.cargaEfectivaKg, unidad: unidadPeso))
                        .font(.body.monospacedDigit().weight(.semibold))
                }
                Slider(value: Binding(get: { ruta.cargaEfectivaKg }, set: { ruta.cargaKg = ($0 / paso(ruta)).rounded() * paso(ruta) }),
                       in: 0...max(1, ruta.cargaMaximaKg))
                    .controlSize(.small)
                Text(ruta.avion.category == .jet
                     ? "Pasajeros con equipaje y carga: unos \(Int(ruta.cargaEfectivaKg / 95)) pasajeros"
                     : "Piloto, pasajeros y equipaje")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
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
            if numero > 1, extra != 0 {
                Text(extra > 0 ? "\(extra) NM más que la recomendada" : "\(-extra) NM menos, pero más vueltas o cambios de aerovía")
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

/// Nivel, tiempo, alternativo, llegada, combustible y pesos del plan elegido.
private struct TarjetaPlan: View {
    let plan: FlightPlanResult
    let llegada: (pista: String?, aproximacion: Procedure?)
    @AppStorage("unidadPeso") private var unidad: UnidadPeso = .kg

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Plan con el \(plan.aircraft.nombreCorto)", systemImage: "list.bullet.clipboard")
                    .font(.headline)
                Spacer()
                Picker("Unidad de peso", selection: $unidad) {
                    ForEach(UnidadPeso.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 80)
                .controlSize(.small)
                .help("Kilos o libras. Siempre ves la otra unidad abajo, más chica.")
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 5) {
                fila("Nivel", "FL\(plan.cruiseFL)" + (plan.cruiseFL * 100 == plan.suggestedCruiseFt ? "" : " (sugerido FL\(plan.suggestedCruiseFt / 100))"))
                fila("Tiempo de vuelo", Self.duracion(plan.flightMinutes))
                if abs(plan.windComponentKt) >= 1 {
                    let w = Int(plan.windComponentKt.rounded())
                    fila("Viento en crucero", w > 0 ? "\(w) kt de cola" : "\(-w) kt de frente")
                }
                fila("Distancia", "\(Int(plan.distanceNm.rounded())) NM")
                fila("Ascenso", "\(Int(plan.topOfClimbNm)) NM · \(Int(plan.geometry.climbMinutes)) min")
                fila("Descenso", "empieza a \(Int(plan.topOfDescentNm)) NM del destino")
                if let pista = llegada.pista {
                    let app = llegada.aproximacion.map { "\(ApproachKind(ident: $0.ident).name) \($0.ident)" } ?? "visual"
                    fila("Llegada", "pista \(pista) · \(app)")
                }
                if let alt = plan.alternate {
                    fila("Alternativo", "\(alt.ident) · \(Int(alt.distanceNm)) NM")
                }
            }
            .font(.callout)

            Divider()
            Text("Combustible").font(.subheadline.weight(.semibold))
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                filaPeso("Rodaje", plan.fuel.taxiKg)
                filaPeso("Viaje", plan.fuel.tripKg)
                filaPeso("Contingencia (5 %)", plan.fuel.contingencyKg)
                filaPeso("Alternativo", plan.fuel.alternateKg)
                filaPeso("Reserva final (\(Int(plan.aircraft.finalReserveMinutes)) min)", plan.fuel.finalReserveKg)
                if plan.fuel.extraKg > 0 { filaPeso("Extra", plan.fuel.extraKg) }
                Divider().gridCellColumns(2)
                filaPeso("Total a cargar", plan.fuel.blockKg, destacado: true)
            }
            .font(.callout)
            Text(plan.windComponentKt == 0
                 ? "Sin datos de viento en altura: se calculó sin viento. Es una estimación para practicar."
                 : "Con el viento en altura de ahora (Open-Meteo). Es una estimación para practicar, no para volar de verdad.")
                .font(.caption2).foregroundStyle(.tertiary)

            Divider()
            Text("Pesos").font(.subheadline.weight(.semibold))
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                filaPeso("Sin combustible (ZFW)", plan.weights.zeroFuelKg, maximo: plan.aircraft.maxZeroFuelKg)
                filaPeso("Despegue (TOW)", plan.weights.takeoffKg, maximo: plan.aircraft.maxTakeoffKg)
                filaPeso("Aterrizaje (LW)", plan.weights.landingKg, maximo: plan.aircraft.maxLandingKg)
            }
            .font(.callout)

            ForEach(plan.warnings, id: \.self) { aviso in
                Label(aviso, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }

    private func fila(_ titulo: String, _ valor: String) -> some View {
        GridRow {
            Text(titulo).foregroundStyle(.secondary)
            Text(valor).monospacedDigit()
        }
    }

    private func filaPeso(_ titulo: String, _ kg: Double, destacado: Bool = false, maximo: Double? = nil) -> some View {
        GridRow {
            Text(titulo).foregroundStyle(destacado ? .primary : .secondary)
            VStack(alignment: .leading, spacing: 0) {
                Text(Peso.texto(kg: kg, unidad: unidad))
                    .monospacedDigit()
                    .fontWeight(destacado ? .bold : .regular)
                    .foregroundStyle(maximo.map { kg > $0 } == true ? Color.orange : Color.primary)
                Text(Peso.equivalente(kg: kg, unidad: unidad) + (maximo.map { " · máx. \(Peso.texto(kg: $0, unidad: unidad))" } ?? ""))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    static func duracion(_ minutos: Double) -> String {
        let m = Int(minutos.rounded())
        return m >= 60 ? "\(m / 60) h \(String(format: "%02d", m % 60)) min" : "\(m) min"
    }
}

/// Unidad de peso preferida. Siempre se muestra la otra como equivalente.
enum UnidadPeso: String, CaseIterable, Identifiable {
    case kg, lb
    var id: String { rawValue }
}

enum Peso {
    static let librasPorKilo = 2.20462

    static func texto(kg: Double, unidad: UnidadPeso) -> String {
        switch unidad {
        case .kg: return FlightPlanCalculator.kg(kg)
        case .lb: return "\(FlightPlanCalculator.thousands(Int((kg * librasPorKilo).rounded()))) lb"
        }
    }

    static func equivalente(kg: Double, unidad: UnidadPeso) -> String {
        texto(kg: kg, unidad: unidad == .kg ? .lb : .kg)
    }
}

extension AircraftProfile {
    var nombreCorto: String {
        switch id {
        case "B738": return "737-800"
        case "A333": return "A330"
        case "C172": return "Cessna 172"
        default: return name
        }
    }
}

/// METAR de salida y llegada, y por qué se eligió cada pista.
private struct TarjetaClima: View {
    @Environment(RutaModel.self) private var ruta
    @State private var verCrudo = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Clima y pistas", systemImage: "cloud.sun")
                    .font(.headline)
                Spacer()
                Toggle("METAR", isOn: $verCrudo)
                    .toggleStyle(.button)
                    .controlSize(.small)
                    .help("Ver el METAR tal cual lo publica la estación")
            }
            if ruta.climaNoDisponible {
                Text("No pude traer el clima (¿sin internet?). Las pistas se eligen por los procedimientos.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            aeropuerto(titulo: "Salida", icao: ruta.origen, metar: ruta.metarOrigen,
                       pista: ruta.pistaSalida, viento: ruta.vientoSalida,
                       sinViento: ruta.rutaElegida?.sid.map { "cualquiera de \($0.runways.joined(separator: "/"))" })
            aeropuerto(titulo: "Llegada", icao: ruta.destino, metar: ruta.metarDestino,
                       pista: ruta.pistaLlegada, viento: ruta.vientoLlegada,
                       sinViento: ruta.llegada.pista.map { "la \($0), la que tiene mejor aproximación" })
            if let eta = ruta.llegadaEstimada, !ruta.climaNoDisponible {
                Divider()
                PronosticoLlegada(eta: eta, destino: ruta.destino, taf: ruta.tafDestino,
                                  alternativo: ruta.alternativo?.ident, tafAlternativo: ruta.tafAlternativo, verCrudo: verCrudo)
            }
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }

    @ViewBuilder
    private func aeropuerto(titulo: String, icao: String, metar: Metar?, pista: String?, viento: RunwayWind?, sinViento: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(titulo).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Text(icao).font(.caption.monospaced().weight(.bold))
                if let cat = metar?.flightCategory {
                    Text(cat)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 4)
                        .background(Self.color(cat).opacity(0.2), in: Capsule())
                        .foregroundStyle(Self.color(cat))
                }
            }
            if let metar {
                Text(metar.summary).font(.callout)
                if verCrudo {
                    Text(metar.raw)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                        .foregroundStyle(.secondary)
                }
            }
            Group {
                if let pista {
                    Text("Pista \(pista), elegida por vos.")
                } else if let viento {
                    Text("Pista \(viento.runway): \(viento.text). Se despega y aterriza contra el viento.")
                } else if let sinViento {
                    Text("Viento flojo: \(sinViento).")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    static func color(_ categoria: String) -> Color {
        switch categoria {
        case "VFR": return .green
        case "MVFR": return .blue
        case "IFR": return .red
        default: return .purple
        }
    }
}

/// La salida y la llegada punto por punto, con las alturas y velocidades que piden.
private struct TarjetaProcedimientos: View {
    let opcion: RouteOption

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Salida y llegada, punto por punto", systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                .font(.headline)
            if let sid = opcion.sid, !opcion.departurePoints.isEmpty {
                tramo("Salida \(sid.ident)", icono: "airplane.departure", puntos: opcion.departurePoints)
            }
            if let star = opcion.star, !opcion.arrivalPoints.isEmpty {
                tramo("Llegada \(star.ident)", icono: "airplane.arrival", puntos: opcion.arrivalPoints)
            }
            Text("«o más»: no pases más bajo. «o menos»: no pases más alto. «máx.»: velocidad tope. El FMC ya las trae cuando elegís la salida y la llegada; acá ves qué esperar. En el perfil están en violeta.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }

    private func tramo(_ titulo: String, icono: String, puntos: [RouteWaypoint]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(titulo, systemImage: icono)
                .font(.subheadline.weight(.semibold))
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 3) {
                ForEach(Array(puntos.enumerated()), id: \.offset) { _, wp in
                    GridRow {
                        Text(wp.ident)
                            .font(.system(.callout, design: .monospaced))
                        Text(wp.restriction?.text ?? "—")
                            .font(.callout)
                            .foregroundStyle(wp.restriction == nil ? Color.secondary.opacity(0.5) : Color.purple)
                    }
                }
            }
        }
    }
}

/// Qué dice el pronóstico (TAF) para la hora de llegada, en el destino y en el alternativo.
private struct PronosticoLlegada: View {
    let eta: Date
    let destino: String
    let taf: Taf?
    let alternativo: String?
    let tafAlternativo: Taf?
    let verCrudo: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Pronóstico si salís ahora (llegada \(eta.formatted(date: .omitted, time: .shortened)))")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            fila(destino, taf, hora: eta)
            if let alternativo {
                // Al alternativo se llegaría más o menos una hora después.
                fila("\(alternativo) (alternativo)", tafAlternativo, hora: eta.addingTimeInterval(3_600))
            }
        }
    }

    @ViewBuilder
    private func fila(_ titulo: String, _ taf: Taf?, hora: Date) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(titulo).font(.caption.monospaced().weight(.bold))
                if let peor = taf?.worstCategory(at: hora) {
                    Text(peor.code)
                        .font(.caption2.weight(.bold))
                        .padding(.horizontal, 4)
                        .background(TarjetaClima.color(peor.code).opacity(0.2), in: Capsule())
                        .foregroundStyle(TarjetaClima.color(peor.code))
                }
            }
            if let taf {
                let c = taf.conditions(at: hora)
                if let main = c.main {
                    Text(main.summary.isEmpty ? "sin cambios importantes" : main.summary).font(.callout)
                } else {
                    Text("El pronóstico no llega a esa hora.").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Array(c.possible.enumerated()), id: \.offset) { _, p in
                    Text("Puede haber" + (p.probability.map { " (\($0) %)" } ?? "") + ": \(p.summary)")
                        .font(.caption)
                        .foregroundStyle(p.category >= .ifr ? Color.orange : Color.secondary)
                }
                if let peor = taf.worstCategory(at: hora), peor >= .ifr {
                    Label(peor.meaning.prefix(1).uppercased() + peor.meaning.dropFirst() + ".", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if verCrudo {
                    Text(taf.raw).font(.caption.monospaced()).textSelection(.enabled).foregroundStyle(.secondary)
                }
            } else {
                Text("Sin pronóstico (los aeródromos chicos no publican TAF).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// Guardar el plan para el FMC de X-Plane y explicar cómo cargarlo.
private struct TarjetaCargar: View {
    @Environment(RutaModel.self) private var ruta
    @Environment(NavegacionModel.self) private var nav
    @Environment(PruebasModel.self) private var pruebas
    let avion: AircraftProfile
    @AppStorage("motoresEncendidos") private var motores = true
    @AppStorage("climaReal") private var climaReal = false

    private var nombre: String { "\(ruta.origen)\(ruta.destino)" }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Cargar en X-Plane", systemImage: "square.and.arrow.down.on.square")
                .font(.headline)
            Button {
                ruta.guardarFMS(nav: nav, carpeta: pruebas.carpetaXPlane)
            } label: {
                Label("Guardar \(nombre).fms para el FMC", systemImage: "externaldrive.badge.plus")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .help("Lo guarda en X-Plane 12/Output/FMS plans/, donde lo busca el FMC")
            if let url = ruta.fmsGuardado {
                Label("Guardado en Output/FMS plans/\(url.lastPathComponent)", systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(Array(pasos.enumerated()), id: \.offset) { i, paso in
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text("\(i + 1)").font(.caption.weight(.bold)).foregroundStyle(Color.accentColor)
                            Text(paso).font(.callout).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                Button("Mostrar en Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    .controlSize(.small)
            }
            if let error = ruta.fmsError {
                Label(error, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
            }

            Divider()
            Button {
                Task { await ruta.volarEnXPlane(nav: nav, carpeta: pruebas.carpetaXPlane, climaReal: climaReal, motores: motores) }
            } label: {
                Label("Volar en X-Plane", systemImage: "airplane.departure")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled({ if case .iniciando = ruta.vuelo { return true } else { return false } }())
            .help("Pone el avión en un puesto de \(ruta.origen) con el combustible y la carga del plan. X-Plane tiene que estar abierto.")
            Toggle("Motores encendidos (más fácil para empezar)", isOn: $motores)
                .font(.caption)
            Toggle("Clima real de X-Plane", isOn: $climaReal)
                .font(.caption)
                .help("Con clima real, X-Plane 12.4.4 a veces se cierra cuando llueve. Sin clima real se usa uno parecido al METAR, sin lluvia.")
            switch ruta.vuelo {
            case .inactivo: EmptyView()
            case .iniciando(let texto):
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text(texto).font(.caption).foregroundStyle(.secondary) }
            case .listo(let texto):
                Label(texto, systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
            case .error(let texto):
                Label(texto, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
            }
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }

    private var pasos: [String] {
        switch avion.category {
        case .jet:
            return [
                "En el FMC apretá INDEX → ROUTE MENU → CO ROUTE LIST.",
                "Elegí «\(nombre).F» con la tecla de al lado: se cargan salida, aerovías, llegada y aproximación.",
                "Arriba dice ACT FPLN: la ruta ya está activa. Si se prende la luz de EXEC, apretala.",
                "En LEGS revisá que los puntos coincidan con el mapa de Copiloto.",
            ]
        case .piston:
            return [
                "En el G1000 apretá FPL.",
                "Con MENU abrí la lista de planes y elegí \(nombre).",
                "Revisá que los puntos coincidan con el mapa de Copiloto y activalo.",
            ]
        }
    }
}
