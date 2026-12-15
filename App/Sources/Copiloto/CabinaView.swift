import PlanEngine
import RouteEngine
import SwiftUI
import XPlaneBridge

/// Capas del mapa que se pueden prender y apagar.
struct Capas: Equatable {
    var ruta = true
    var aeropuertos = true
    var radioayudas = true
    var puntos = true
    var aerovias = true
    var avion = true
    var estilo: EstiloMapa = EstiloMapa(rawValue: UserDefaults.standard.string(forKey: "estiloMapa") ?? "") ?? .claro
}

/// Cómo se ve el mapa de fondo.
enum EstiloMapa: String, CaseIterable, Identifiable {
    /// Blanco y gris, para que resalten la ruta y los puntos (como una carta).
    case claro
    /// El mapa normal, con colores y relieve.
    case normal
    case satelite
    var id: String { rawValue }
    var nombre: String {
        switch self {
        case .claro: return "Claro"
        case .normal: return "Normal"
        case .satelite: return "Satélite"
        }
    }
}

/// La ventana principal: a la izquierda el recorrido y los tramos, el mapa al centro
/// y a la derecha la búsqueda de rutas y el plan, la ficha del lugar elegido o las pruebas.
struct CabinaView: View {
    enum PanelDerecho: String, CaseIterable, Identifiable {
        case ruta = "Ruta"
        case lugar = "Lugar"
        case pruebas = "Pruebas"
        var id: String { rawValue }
    }

    @State private var capas = Capas()
    @State private var panel: PanelDerecho = .ruta
    @State private var verIA = false
    @AppStorage("tema") private var tema: Tema = .oscuro
    @Environment(NavegacionModel.self) private var nav
    @Environment(PruebasModel.self) private var pruebas
    @Environment(RutaModel.self) private var ruta
    @Environment(EnVivoModel.self) private var enVivo
    @Environment(TutorialModel.self) private var tutorial

    private var centro: some View {
        ZStack(alignment: .topLeading) {
            MapaView(capas: capas)
                .marcaTutorial("mapa")
            CapasPanel(capas: $capas)
                .marcaTutorial("capas")
                .padding(12)
                .fixedSize()
            BuscadorView()
                .marcaTutorial("buscador")
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .topTrailing)
                .padding(.trailing, 44)
            AvanceEnVivo()
                .padding(.top, 60)
                .frame(maxWidth: .infinity, alignment: .top)
            if capas.ruta, let plan = ruta.plan {
                PerfilView(plan: plan, conAvion: true)
                    .marcaTutorial("perfil")
                    .frame(height: 150)
                    .padding(.leading, 12)
                    .padding(.trailing, 70)
                    .padding(.bottom, 12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            PlanPanel()
                .frame(width: 320)
            Divider()
            centro
            Divider()
            VStack(spacing: 0) {
                Picker("Panel", selection: $panel) {
                    ForEach(PanelDerecho.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .marcaTutorial("pestanas")
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 4)
                switch panel {
                case .ruta: RutaView()
                case .lugar: DetalleLugarView()
                case .pruebas: PruebasView()
                }
            }
            .frame(width: 360)
            .background(Estilo.fondo)
        }
        .overlayPreferenceValue(MarcasTutorial.self) { marcas in
            if let paso = tutorial.paso, let i = tutorial.indice {
                GeometryReader { geo in
                    CapaTutorial(paso: paso, numero: i + 1, total: TutorialModel.pasos.count,
                                 marco: paso.objetivo.flatMap { marcas[$0] }.map { geo[$0] },
                                 tamano: geo.size,
                                 buscando: paso.necesitaRuta && ruta.calculando,
                                 siguiente: { tutorial.siguiente() },
                                 atras: { tutorial.atras() },
                                 cerrar: { tutorial.terminar() })
                }
                .transition(.opacity)
            }
        }
        .onChange(of: tutorial.indice) { _, i in
            guard let i else { return }
            let paso = TutorialModel.pasos[i]
            panel = .ruta
            if paso.objetivo == "perfil" { capas.ruta = true }
            if paso.necesitaRuta, ruta.opciones.isEmpty, !ruta.calculando, nav.indice != nil {
                ruta.calcular(nav: nav, carpeta: pruebas.carpetaXPlane)
            }
        }
        .navigationTitle("Copiloto")
        .navigationSubtitle("Fase 3 · cargar y volar en X-Plane")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                EstadoXPlane()
            }
            ToolbarItem(placement: .primaryAction) {
                Button { verIA.toggle() } label: {
                    Label("Copiloto IA", systemImage: "bubble.left.and.text.bubble.right")
                }
                .help("El chat con el copiloto (llega en la fase 4)")
                .popover(isPresented: $verIA, arrowEdge: .bottom) {
                    ChatPanel().frame(width: 300, height: 260)
                }
                .marcaTutorial("chat")
            }
            ToolbarItem(placement: .primaryAction) {
                Button { tutorial.empezar() } label: {
                    Label("Cómo usar Copiloto", systemImage: "questionmark.circle")
                }
                .help("Cómo usar Copiloto: te muestra dónde está cada cosa")
            }
            ToolbarItem(placement: .primaryAction) {
                Picker("Tema", selection: $tema) {
                    ForEach(Tema.allCases) { Text($0.nombre).tag($0) }
                }
                .pickerStyle(.segmented)
                .help("Ventana en modo claro u oscuro")
            }
        }
        .task {
            nav.preparar(carpeta: pruebas.carpetaXPlane)
            enVivo.empezar()
            if let n = tutorial.abrirAlEmpezar {
                try? await Task.sleep(for: .seconds(1.2))
                tutorial.empezar(en: n)
            }
        }
        .onChange(of: pruebas.carpetaXPlane) { _, nueva in
            nav.preparar(carpeta: nueva)
        }
        .onChange(of: nav.seleccionado?.id) { _, nuevo in
            if nuevo != nil { panel = .lugar }
        }
        .onChange(of: ruta.pedidosDePanel) { _, _ in
            panel = .ruta
        }
        .onChange(of: nav.estado) { _, _ in
            ruta.calcularSiLoPideLaPrueba(nav: nav, carpeta: pruebas.carpetaXPlane)
        }
    }
}

/// Si X-Plane está abierto, en la barra de arriba.
private struct EstadoXPlane: View {
    @Environment(EnVivoModel.self) private var enVivo

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(texto).font(.caption)
        }
        .padding(.horizontal, 8)
        .help(ayuda)
    }

    private var color: Color {
        switch enVivo.estado {
        case .conectado: return .green
        case .buscando: return .gray
        case .sinPermiso, .error: return .orange
        }
    }

    private var texto: String {
        switch enVivo.estado {
        case .conectado(let version): return version
        case .buscando: return "X-Plane cerrado"
        case .sinPermiso: return "X-Plane: falta un permiso"
        case .error: return "X-Plane no contesta"
        }
    }

    private var ayuda: String {
        switch enVivo.estado {
        case .conectado: return "Conectado: el avión aparece en el mapa."
        case .buscando: return "Cuando abras X-Plane se conecta solo."
        case .sinPermiso: return "En X-Plane: Ajustes → Red → activá «Aceptar conexiones entrantes» (Web API)."
        case .error(let detalle): return detalle
        }
    }
}

/// Próximo punto y cuánto falta, arriba del mapa, mientras volás.
/// Lo único que cambia cada segundo con X-Plane: va aparte para no redibujar toda la ventana.
private struct AvanceEnVivo: View {
    @Environment(EnVivoModel.self) private var enVivo
    @Environment(RutaModel.self) private var ruta

    var body: some View {
        // Solo volando y cerca de la ruta planificada; si estás en tierra o volando otra cosa, no molesta.
        if let avance = enVivo.avance(en: ruta.rutaElegida), let p = enVivo.posicion,
           p.groundSpeedKt > 40, abs(avance.crossTrackNm) < 50 {
            AvanceView(avance: avance, posicion: p, plan: ruta.plan)
        }
    }
}

private struct AvanceView: View {
    let avance: RouteProgress
    let posicion: AircraftPosition
    let plan: FlightPlanResult?

    private static func altura(_ ft: Double) -> String {
        ft >= 18_000 ? "FL\(Int((ft / 100).rounded()))" : "\(Int((ft / 100).rounded()) * 100) ft"
    }

    var body: some View {
        HStack(spacing: 14) {
            dato("Próximo", "\(avance.next.ident) · \(Int(avance.distanceToNextNm.rounded())) NM")
            dato("Faltan", "\(Int(avance.remainingNm.rounded())) NM")
            dato("Altura", Self.altura(posicion.altitudeFt))
            if let plan {
                let previsto = plan.plannedAltitudeFt(atNm: plan.distanceNm - avance.remainingNm)
                let diferencia = posicion.altitudeFt - previsto
                if abs(diferencia) >= 2_000 {
                    dato("Según el perfil", "\(Self.altura(previsto)) · \(FlightPlanCalculator.thousands(Int(abs(diferencia) / 100) * 100)) ft \(diferencia > 0 ? "alto" : "bajo")")
                        .foregroundStyle(.orange)
                } else {
                    dato("Según el perfil", Self.altura(previsto))
                }
            }
            dato("Velocidad", "\(Int(posicion.groundSpeedKt.rounded())) kt")
            // Solo informa: volar fuera de la ruta planificada (practicar, desvíos) no es un error.
            if abs(avance.crossTrackNm) >= 3, abs(avance.crossTrackNm) < 50 {
                dato("Te corriste", String(format: "%.0f NM a la %@", abs(avance.crossTrackNm), avance.crossTrackNm > 0 ? "derecha" : "izquierda"))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }

    private func dato(_ titulo: String, _ valor: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(titulo).font(.caption2).foregroundStyle(.secondary)
            Text(valor).font(.system(.callout, design: .rounded).weight(.semibold).monospacedDigit())
        }
    }
}

/// Lugar del chat con el copiloto. La IA llega en la fase 4.
private struct ChatPanel: View {
    @State private var texto = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Copiloto", systemImage: "bubble.left.and.text.bubble.right")
                .font(.headline)
            Text("Acá vas a pedir el vuelo con tus palabras y el copiloto te va a explicar cada paso.")
                .font(.callout)
                .foregroundStyle(.secondary)
            Text("Llega en la fase 4. Todo lo demás funciona sin IA.")
                .font(.footnote)
                .foregroundStyle(.tertiary)
            Spacer()
            TextField("Ej: quiero ir de Aeroparque a Córdoba en el 737", text: $texto, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .disabled(true)
        }
        .padding(16)
        .background(.background.secondary)
    }
}

/// Botón chico arriba a la izquierda del mapa: abre las capas y el estilo del mapa en un globo.
private struct CapasPanel: View {
    @Binding var capas: Capas
    @State private var abierto = false

    var body: some View {
        Button { abierto.toggle() } label: {
            Image(systemName: "square.3.layers.3d")
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
        .shadow(color: .black.opacity(0.12), radius: 4, y: 1)
        .help("Capas y estilo del mapa")
        .popover(isPresented: $abierto, arrowEdge: .trailing) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Mostrar").font(.caption).foregroundStyle(.secondary)
                Toggle("Ruta", isOn: $capas.ruta)
                Toggle("Aeropuertos", isOn: $capas.aeropuertos)
                Toggle("Radioayudas", isOn: $capas.radioayudas)
                Toggle("Puntos", isOn: $capas.puntos)
                Toggle("Aerovías", isOn: $capas.aerovias)
                Toggle("Avión", isOn: $capas.avion)
                Text("Mapa").font(.caption).foregroundStyle(.secondary).padding(.top, 6)
                Picker("Mapa", selection: $capas.estilo) {
                    ForEach(EstiloMapa.allCases) { Text($0.nombre).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .onChange(of: capas.estilo) { _, nuevo in UserDefaults.standard.set(nuevo.rawValue, forKey: "estiloMapa") }
            }
            .toggleStyle(.checkbox)
            .font(.callout)
            .padding(12)
            .frame(width: 200)
        }
    }
}
