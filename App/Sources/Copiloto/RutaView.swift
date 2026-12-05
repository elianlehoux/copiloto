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
    @Environment(TutorialModel.self) private var tutorial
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
                .onChange(of: tutorial.indice) { _, _ in
                    guard let destino = tutorial.paso?.desplazar else { return }
                    withAnimation { lector.scrollTo(destino, anchor: .top) }
                }
                .onChange(of: ruta.opciones.count) { _, n in
                    if n > 0, let destino = tutorial.paso?.desplazar {
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(300))
                            withAnimation { lector.scrollTo(destino, anchor: .top) }
                        }
                    }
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
                formulario(ruta: ruta).id("arriba")
                estado
                if !ruta.opciones.isEmpty {
                    let base = ruta.opciones.first?.distanceNm ?? 0
                    VStack(alignment: .leading, spacing: 8) {
                        RotuloSeccion(texto: "Rutas")
                        ForEach(Array(ruta.opciones.enumerated()), id: \.element.id) { i, opcion in
                            TarjetaRuta(opcion: opcion, numero: i + 1, elegida: i == ruta.elegida, distanciaBase: base)
                                .onTapGesture { ruta.elegir(i, nav: nav) }
                        }
                    }
                    .id("rutas")
                    .marcaTutorial("rutas")
                    if let plan = ruta.plan {
                        TarjetaPlan(plan: plan, llegada: ruta.llegada).id("plan").marcaTutorial("plan")
                    }
                    TarjetaClima().id("clima")
                    if let plan = ruta.plan {
                        TarjetaCargar(avion: plan.aircraft).id("cargar").marcaTutorial("cargar")
                        Color.clear.frame(height: 0).id("guia")
                        tarjetaGuia(plan).marcaTutorial("guia")
                        if let elegida = ruta.rutaElegida, !elegida.departurePoints.isEmpty || !elegida.arrivalPoints.isEmpty {
                            TarjetaProcedimientos(opcion: elegida).id("procedimientos")
                        }
                    }
                    if let elegida = ruta.rutaElegida {
                        ComoSeLee(opcion: elegida)
                    }
                }
            }
            .padding(12)
        }
        .background(Estilo.fondo)
    }

    private func formulario(ruta: RutaModel) -> some View {
        @Bindable var ruta = ruta
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                CampoAeropuerto(titulo: "Desde", texto: $ruta.origen, nombre: ruta.nombreAeropuerto(ruta.origen, indice: nav.indice))
                Button { ruta.invertir() } label: {
                    Image(systemName: "arrow.left.arrow.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.accentColor)
                        .frame(width: 30, height: 30)
                        .background(Estilo.relleno, in: Circle())
                        .overlay(Circle().strokeBorder(Estilo.borde))
                }
                .buttonStyle(.plain)
                .help("Invertir origen y destino")
                CampoAeropuerto(titulo: "Hasta", texto: $ruta.destino, nombre: ruta.nombreAeropuerto(ruta.destino, indice: nav.indice), derecha: true)
            }
            .marcaTutorial("aeropuertos")
            VStack(alignment: .leading, spacing: 12) {
            Picker("Avión", selection: Binding(get: { ruta.avion.id }, set: { id in
                if let a = AircraftProfile.named(id) { ruta.avion = a }
            })) {
                ForEach(AircraftProfile.builtIn) { Text($0.nombreCorto).tag($0.id) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .help("Los aviones que trae X-Plane 12")
            HStack(alignment: .top, spacing: 10) {
                crucero(ruta: ruta).cajita()
                carga(ruta: ruta).cajita()
            }
            }
            .marcaTutorial("avion")
            if !ruta.pistasOrigen.isEmpty || !ruta.pistasDestino.isEmpty {
                HStack(alignment: .top, spacing: 10) {
                    selectorPista("Pista de salida", seleccion: $ruta.pistaSalida, pistas: ruta.pistasOrigen)
                    selectorPista("Pista de llegada", seleccion: $ruta.pistaLlegada, pistas: ruta.pistasDestino)
                }
            }
            Button {
                ruta.calcular(nav: nav, carpeta: pruebas.carpetaXPlane)
            } label: {
                Text("Buscar rutas")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(ruta.calculando || nav.indice == nil)
            .marcaTutorial("buscar")
        }
        .tarjeta()
    }

    private func crucero(ruta: RutaModel) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Crucero").font(Estilo.clave).foregroundStyle(.secondary)
            if let manual = ruta.nivelManual {
                HStack(spacing: 2) {
                    Text("FL\(manual)").font(Estilo.valor)
                    Stepper("Nivel de crucero", value: Binding(get: { manual }, set: { ruta.nivelManual = $0 }),
                            in: 30...(ruta.avion.ceilingFt / 100), step: 10)
                        .labelsHidden()
                        .controlSize(.small)
                }
                Button("Volver a automático") { ruta.nivelManual = nil }
                    .buttonStyle(.link)
                    .font(Estilo.clave)
            } else {
                Text(ruta.plan.map { "FL\($0.cruiseFL)" } ?? "Auto").font(Estilo.valor)
                HStack(spacing: 3) {
                    Text("Automático ·").font(Estilo.clave).foregroundStyle(.secondary)
                    Button("Elegir") { ruta.nivelManual = ruta.plan?.cruiseFL ?? ruta.nivelParaRuta }
                        .buttonStyle(.link)
                        .font(Estilo.clave)
                }
            }
        }
        .help("Nivel de vuelo: FL350 son unos 35.000 pies. En automático el copiloto elige el más alto que conviene según la distancia, el avión y la regla semicircular (hacia el este impares, hacia el oeste pares).")
    }

    private func carga(ruta: RutaModel) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Carga").font(Estilo.clave).foregroundStyle(.secondary)
            Text(Peso.texto(kg: ruta.cargaEfectivaKg, unidad: unidadPeso)).font(Estilo.valor)
            Slider(value: Binding(get: { ruta.cargaEfectivaKg }, set: { ruta.cargaKg = ($0 / paso(ruta)).rounded() * paso(ruta) }),
                   in: 0...max(1, ruta.cargaMaximaKg))
                .controlSize(.mini)
                .labelsHidden()
            Text(ruta.avion.category == .jet ? "unos \(Int(ruta.cargaEfectivaKg / 95)) pasajeros" : "piloto, pasajeros y equipaje")
                .font(Estilo.clave)
                .foregroundStyle(.secondary)
        }
        .help("Pasajeros con equipaje y carga en bodega")
    }

    private func selectorPista(_ titulo: String, seleccion: Binding<String?>, pistas: [String]) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(titulo).font(Estilo.clave).foregroundStyle(.secondary)
            Picker(titulo, selection: seleccion) {
                Text("Cualquiera").tag(String?.none)
                ForEach(pistas, id: \.self) { Text($0).tag(String?.some($0)) }
            }
            .labelsHidden()
            .controlSize(.small)
            .disabled(pistas.isEmpty)
        }
        .cajita()
    }

    @ViewBuilder private var estado: some View {
        Group {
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
        .padding(.horizontal, 4)
    }
}

private struct CampoAeropuerto: View {
    let titulo: String
    @Binding var texto: String
    let nombre: String?
    var derecha = false

    var body: some View {
        VStack(alignment: derecha ? .trailing : .leading, spacing: 1) {
            Text(titulo).font(Estilo.clave).foregroundStyle(.secondary)
            TextField("OACI o ciudad", text: $texto)
                .textFieldStyle(.plain)
                .font(.system(size: 24, weight: .bold))
                .multilineTextAlignment(derecha ? .trailing : .leading)
                .autocorrectionDisabled()
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Estilo.relleno, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(nombre ?? " ")
                .font(Estilo.clave)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .frame(maxWidth: .infinity, alignment: derecha ? .trailing : .leading)
    }
}

private struct TarjetaRuta: View {
    @Environment(RutaModel.self) private var ruta
    let opcion: RouteOption
    let numero: Int
    let elegida: Bool
    let distanciaBase: Double

    var body: some View {
        let extra = Int((opcion.distanceNm - distanciaBase).rounded())
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(numero == 1 ? "Recomendada" : "Alternativa \(numero - 1)")
                    .font(.system(size: 12, weight: elegida ? .bold : .semibold))
                    .foregroundStyle(elegida ? Color.accentColor : .secondary)
                Spacer()
                Text("\(Int(opcion.distanceNm.rounded())) NM")
                    .font(.system(size: 15, weight: elegida ? .bold : .semibold).monospacedDigit())
                if numero > 1, extra != 0 {
                    Text(extra > 0 ? "+\(extra)" : "−\(-extra)")
                        .font(Estilo.clave.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .help(extra > 0 ? "\(extra) NM más que la recomendada" : "\(-extra) NM menos, pero más vueltas o cambios de aerovía")
                }
            }
            Text(opcion.routeString)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(elegida ? Color.primary : Color.secondary)
                .lineSpacing(2)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if elegida {
                HStack(spacing: 6) {
                    if let sid = opcion.sid { Chip(texto: "Salida \(sid.ident)") }
                    if let star = opcion.star { Chip(texto: "Llegada \(star.ident)") }
                    Chip(texto: opcion.airwayChanges == 1 ? "1 cambio" : "\(opcion.airwayChanges) cambios")
                        .help("Cambios de aerovía en el camino")
                    Spacer(minLength: 0)
                    Button { ruta.copiarRutaElegida() } label: {
                        Image(systemName: "doc.on.doc").font(.system(size: 11))
                    }
                    .buttonStyle(.borderless)
                    .help("Copiar la ruta (para SimBrief o el FMC)")
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Estilo.tarjeta, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(elegida ? Color.accentColor : Estilo.borde, lineWidth: elegida ? 2 : 1)
        )
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// Explicación pieza por pieza de la ruta elegida, para aprender a leerla.
private struct ComoSeLee: View {
    let opcion: RouteOption

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TituloTarjeta("Cómo se lee esta ruta")
            ForEach(Array(RutaModel.explicacion(de: opcion).enumerated()), id: \.offset) { _, parte in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(parte.titulo)
                        .font(.system(size: 11, weight: .bold, design: .monospaced))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Estilo.chip, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    Text(parte.texto)
                        .font(.system(size: 13))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .tarjeta()
    }
}

/// Nivel, tiempo, alternativo, llegada, combustible y pesos del plan elegido.
private struct TarjetaPlan: View {
    let plan: FlightPlanResult
    let llegada: (pista: String?, aproximacion: Procedure?)
    @AppStorage("unidadPeso") private var unidad: UnidadPeso = .kg

    private struct Parte: Identifiable {
        let nombre: String
        let kg: Double
        let color: Color
        var id: String { nombre }
    }

    private static let explicacion = [
        "Viaje": "Lo que se quema de pista a pista.",
        "Reserva": "Para volar 30 minutos más si hace falta esperar.",
        "Alternativo": "Para ir al aeropuerto alternativo si no podés aterrizar.",
        "Contingencia": "Un 5 % extra por si el viento o la ruta cambian.",
        "Rodaje": "Lo que se usa en tierra antes de despegar.",
    ]

    private var partes: [Parte] {
        var r = [
            Parte(nombre: "Viaje", kg: plan.fuel.tripKg, color: .accentColor),
            Parte(nombre: "Reserva", kg: plan.fuel.finalReserveKg, color: .indigo),
            Parte(nombre: "Alternativo", kg: plan.fuel.alternateKg, color: Color(white: 0.56)),
            Parte(nombre: "Contingencia", kg: plan.fuel.contingencyKg, color: Color(white: 0.76)),
            Parte(nombre: "Rodaje", kg: plan.fuel.taxiKg, color: Color(white: 0.76)),
        ]
        if plan.fuel.extraKg > 0 { r.append(Parte(nombre: "Extra", kg: plan.fuel.extraKg, color: Color(white: 0.76))) }
        return r.filter { $0.kg > 0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TituloTarjeta(texto: "Plan con el \(plan.aircraft.nombreCorto)") {
                Picker("Unidad de peso", selection: $unidad) {
                    ForEach(UnidadPeso.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 76)
                .controlSize(.small)
                .help("Kilos o libras. Siempre ves la otra unidad, más chica.")
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 10) {
                GridRow {
                    Dato(titulo: "Nivel", valor: "FL\(plan.cruiseFL)",
                         detalle: plan.cruiseFL * 100 == plan.suggestedCruiseFt ? nil : "sugerido FL\(plan.suggestedCruiseFt / 100)")
                    Dato(titulo: "Tiempo de vuelo", valor: Self.duracion(plan.flightMinutes))
                }
                GridRow {
                    Dato(titulo: "Distancia", valor: "\(Int(plan.distanceNm.rounded())) NM")
                    viento
                }
            }
            VStack(spacing: 6) {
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
            Rectangle().fill(Estilo.linea).frame(height: 1)
            combustible
            Rectangle().fill(Estilo.linea).frame(height: 1)
            VStack(alignment: .leading, spacing: 10) {
                BarraPeso(titulo: "Despegue (TOW)", kg: plan.weights.takeoffKg, maximo: plan.aircraft.maxTakeoffKg, unidad: unidad)
                BarraPeso(titulo: "Aterrizaje (LW)", kg: plan.weights.landingKg, maximo: plan.aircraft.maxLandingKg, unidad: unidad)
                BarraPeso(titulo: "Sin combustible (ZFW)", kg: plan.weights.zeroFuelKg, maximo: plan.aircraft.maxZeroFuelKg, unidad: unidad)
            }
            ForEach(plan.warnings, id: \.self) { aviso in
                Label(aviso, systemImage: "exclamationmark.triangle")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tarjeta()
    }

    @ViewBuilder private var viento: some View {
        let w = Int(plan.windComponentKt.rounded())
        if w == 0 {
            Dato(titulo: "Viento en crucero", valor: "—", detalle: "sin datos o calmo")
        } else {
            Dato(titulo: "Viento en crucero", valor: "\(abs(w)) kt", detalle: w > 0 ? "de cola" : "de frente")
        }
    }

    private var combustible: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Combustible a cargar").font(.system(size: 13, weight: .semibold))
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text(Peso.texto(kg: plan.fuel.blockKg, unidad: unidad)).font(Estilo.valor)
                    Text(Peso.equivalente(kg: plan.fuel.blockKg, unidad: unidad)).font(Estilo.clave).foregroundStyle(.secondary)
                }
            }
            GeometryReader { g in
                let total = max(1, partes.reduce(0) { $0 + $1.kg })
                let libre = g.size.width - CGFloat(max(0, partes.count - 1)) * 2
                HStack(spacing: 2) {
                    ForEach(partes) { p in
                        Rectangle().fill(p.color).frame(width: max(1, libre * p.kg / total))
                    }
                }
            }
            .frame(height: 8)
            .clipShape(Capsule())
            LazyVGrid(columns: [GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading)], spacing: 4) {
                ForEach(partes) { p in
                    HStack(spacing: 5) {
                        Circle().fill(p.color).frame(width: 7, height: 7)
                        Text(p.nombre).foregroundStyle(.secondary)
                        Text(Peso.texto(kg: p.kg, unidad: unidad)).monospacedDigit()
                    }
                    .font(.system(size: 11))
                    .lineLimit(1)
                    .help((Self.explicacion[p.nombre].map { "\($0) " } ?? "") + Peso.equivalente(kg: p.kg, unidad: unidad))
                }
            }
            Text(plan.windComponentKt == 0
                 ? "Sin datos de viento en altura: se calculó sin viento. Es una estimación para practicar."
                 : "Con el viento en altura de ahora (Open-Meteo). Es una estimación para practicar, no para volar de verdad.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func fila(_ titulo: String, _ valor: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(titulo).foregroundStyle(.secondary)
            Spacer(minLength: 8)
            Text(valor).monospacedDigit().multilineTextAlignment(.trailing)
        }
        .font(.system(size: 12))
    }

    static func duracion(_ minutos: Double) -> String {
        let m = Int(minutos.rounded())
        return m >= 60 ? "\(m / 60) h \(String(format: "%02d", m % 60)) min" : "\(m) min"
    }
}

/// Un peso contra su máximo, con barrita: verde si entra, naranja si se pasa.
private struct BarraPeso: View {
    let titulo: String
    let kg: Double
    let maximo: Double
    let unidad: UnidadPeso

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(titulo).font(.system(size: 12, weight: .semibold))
                Spacer()
                Text("\(Peso.texto(kg: kg, unidad: unidad)) de \(Peso.texto(kg: maximo, unidad: unidad))")
                    .font(.system(size: 12).monospacedDigit())
                    .foregroundStyle(kg > maximo ? Color.orange : Color.secondary)
            }
            BarraFina(fraccion: kg / max(1, maximo), color: kg > maximo ? .orange : .green)
            Text(Peso.equivalente(kg: kg, unidad: unidad) + " · máx. " + Peso.equivalente(kg: maximo, unidad: unidad))
                .font(.system(size: 10).monospacedDigit())
                .foregroundStyle(.tertiary)
        }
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
        VStack(alignment: .leading, spacing: 12) {
            TituloTarjeta(texto: "Clima y pistas") {
                Toggle("METAR", isOn: $verCrudo)
                    .toggleStyle(.button)
                    .controlSize(.small)
                    .help("Ver el METAR tal cual lo publica la estación")
            }
            if ruta.climaNoDisponible {
                Text("No pude traer el clima (¿sin internet?). Las pistas se eligen por los procedimientos.")
                    .font(Estilo.clave).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            aeropuerto(titulo: "Salida", icao: ruta.origen, metar: ruta.metarOrigen, placa: ruta.pistaDeSalida,
                       pista: ruta.pistaSalida, viento: ruta.vientoSalida,
                       sinViento: ruta.rutaElegida?.sid.map { "cualquiera de \($0.runways.joined(separator: "/"))" })
            let llegada = ruta.llegada
            aeropuerto(titulo: "Llegada", icao: ruta.destino, metar: ruta.metarDestino, placa: llegada.pista,
                       pista: ruta.pistaLlegada, viento: ruta.vientoLlegada,
                       sinViento: llegada.pista.map { "la \($0), la que tiene mejor aproximación" },
                       aproximacion: llegada.aproximacion.map { "\(ApproachKind(ident: $0.ident).name) \($0.ident)" })
            if let eta = ruta.llegadaEstimada, !ruta.climaNoDisponible {
                Rectangle().fill(Estilo.linea).frame(height: 1)
                PronosticoLlegada(eta: eta, destino: ruta.destino, taf: ruta.tafDestino,
                                  alternativo: ruta.alternativo?.ident, tafAlternativo: ruta.tafAlternativo, verCrudo: verCrudo)
            }
        }
        .tarjeta()
    }

    @ViewBuilder
    private func aeropuerto(titulo: String, icao: String, metar: Metar?, placa: String?, pista: String?, viento: RunwayWind?,
                            sinViento: String?, aproximacion: String? = nil) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(placa ?? "—")
                .font(.system(size: 13, weight: .bold, design: .rounded).monospacedDigit())
                .frame(minWidth: 34)
                .padding(.vertical, 3)
                .padding(.horizontal, 3)
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.primary, lineWidth: 1.5))
                .help("Pista")
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("\(titulo) \(icao)" + (aproximacion.map { " · \($0)" } ?? ""))
                        .font(.system(size: 13, weight: .semibold))
                    if let cat = metar?.flightCategory {
                        Text(cat)
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 5)
                            .background(Self.color(cat).opacity(0.18), in: Capsule())
                            .foregroundStyle(Self.color(cat))
                    }
                }
                if let metar {
                    Text(metar.summary).font(.system(size: 12))
                        .fixedSize(horizontal: false, vertical: true)
                    if verCrudo {
                        Text(metar.raw)
                            .font(.system(size: 11, design: .monospaced))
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
                .font(Estilo.clave)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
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
        VStack(alignment: .leading, spacing: 12) {
            TituloTarjeta("Salida y llegada, punto por punto")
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
        .tarjeta()
    }

    private func tramo(_ titulo: String, icono: String, puntos: [RouteWaypoint]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(titulo, systemImage: icono)
                .font(.system(size: 13, weight: .semibold))
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 3) {
                ForEach(Array(puntos.enumerated()), id: \.offset) { _, wp in
                    GridRow {
                        Text(wp.ident)
                            .font(.system(size: 12, design: .monospaced))
                        Text(wp.restriction?.text ?? "—")
                            .font(.system(size: 12))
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
        VStack(alignment: .leading, spacing: 10) {
            TituloTarjeta("Cargar en X-Plane")
            Button {
                Task { await ruta.volarEnXPlane(nav: nav, carpeta: pruebas.carpetaXPlane, climaReal: climaReal, motores: motores) }
            } label: {
                Label("Volar en X-Plane", systemImage: "airplane.departure")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled({ if case .iniciando = ruta.vuelo { return true } else { return false } }())
            .help("Pone el avión en un puesto de \(ruta.origen) con el combustible y la carga del plan. X-Plane tiene que estar abierto.")
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Motores encendidos (más fácil para empezar)", isOn: $motores)
                Toggle("Clima real de X-Plane", isOn: $climaReal)
                    .help("Con clima real, X-Plane 12.4.4 a veces se cierra cuando llueve. Sin clima real se usa uno parecido al METAR, sin lluvia.")
            }
            .font(.system(size: 12))
            switch ruta.vuelo {
            case .inactivo: EmptyView()
            case .iniciando(let texto):
                HStack(spacing: 6) { ProgressView().controlSize(.small); Text(texto).font(.caption).foregroundStyle(.secondary) }
            case .listo(let texto):
                Label(texto, systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(.green)
            case .error(let texto):
                Label(texto, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
            }

            Rectangle().fill(Estilo.linea).frame(height: 1)
            Button {
                ruta.guardarFMS(nav: nav, carpeta: pruebas.carpetaXPlane)
            } label: {
                Text("Guardar \(nombre).fms para el FMC")
                    .frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .help("Lo guarda en X-Plane 12/Output/FMS plans/, donde lo busca el FMC")
            if let url = ruta.fmsGuardado {
                Label("Guardado en Output/FMS plans/\(url.lastPathComponent)", systemImage: "checkmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(pasos.enumerated()), id: \.offset) { i, paso in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text("\(i + 1)")
                                .font(.system(size: 11, weight: .bold).monospacedDigit())
                                .foregroundStyle(Color.accentColor)
                                .frame(width: 18, height: 18)
                                .background(Color.accentColor.opacity(0.12), in: Circle())
                            Text(paso).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .cajita()
                Button("Mostrar en Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                    .buttonStyle(.link)
                    .font(.caption)
            }
            if let error = ruta.fmsError {
                Label(error, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
            }
        }
        .tarjeta()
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
