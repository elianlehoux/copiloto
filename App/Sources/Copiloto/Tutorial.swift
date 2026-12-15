import SwiftUI

/// Guía de uso: oscurece la ventana, ilumina una parte y explica qué se hace ahí.
/// Sale sola la primera vez y se vuelve a abrir con el botón ? o con Ayuda › Cómo usar Copiloto.
@MainActor
@Observable
final class TutorialModel {
    struct Paso: Sendable {
        /// Qué parte de la ventana se ilumina (ver `marcaTutorial`). Sin objetivo, el globo va al centro.
        var objetivo: String?
        var titulo: String
        var texto: String
        /// Hasta dónde baja el panel de la derecha.
        var desplazar: String? = nil
        /// Si hace falta una ruta armada para mostrarlo (si no hay, se busca una de ejemplo).
        var necesitaRuta = false
    }

    static let pasos: [Paso] = [
        Paso(objetivo: nil, titulo: "Bienvenido a Copiloto",
             texto: "Te muestro en un minuto dónde está cada cosa y cómo armar tu primer vuelo. Cuando quieras volver a verlo, tocá el botón ? de arriba o el menú Ayuda."),
        Paso(objetivo: "aeropuertos", titulo: "1. De dónde a dónde",
             texto: "En el panel de la izquierda escribí de dónde salís y adónde vas: OACI (SAAP), designador ANAC (PAR) o ciudad. Si querés pasar por algún lado, sumá todos los puntos que quieras. «Automática» busca aerovías; «Manual» va directo de punto a punto."),
        Paso(objetivo: "avion", titulo: "2. Avión, nivel y carga",
             texto: "Elegí el avión: son los que trae X-Plane. El nivel de crucero dejalo en automático. Con la barrita de carga ponés cuántos pasajeros y equipaje llevás.",
             desplazar: "arriba"),
        Paso(objetivo: "buscar", titulo: "3. Buscar rutas",
             texto: "Apretá acá. En Automática, Copiloto arma hasta tres rutas de verdad por aerovías, con la salida y la llegada publicadas. Después, cada punto que agregues, muevas o saques rearma la ruta solo."),
        Paso(objetivo: "rutas", titulo: "4. Elegí una ruta",
             texto: "Tocá la que quieras. La recomendada suele ser la más corta y simple. Queda dibujada en el mapa.",
             desplazar: "rutas", necesitaRuta: true),
        Paso(objetivo: "tramos", titulo: "Tramo por tramo",
             texto: "Tu ruta como un plan de navegación: cada punto, por qué aerovía o directo, el rumbo magnético y la distancia. Sirve para entenderla y aprender a armarla a mano.",
             necesitaRuta: true),
        Paso(objetivo: "mapa", titulo: "El mapa",
             texto: "Ahí ves tu ruta. Arrastrá para moverte y usá la rueda o el trackpad para acercarte. Tocá un aeropuerto para ver sus pistas y frecuencias.",
             necesitaRuta: true),
        Paso(objetivo: "capas", titulo: "Qué se ve en el mapa",
             texto: "Con este botón prendés o apagás aeropuertos, aerovías, el avión y el resto, y elegís el mapa: «Claro» es blanco, como una carta."),
        Paso(objetivo: "buscador", titulo: "Buscar un lugar",
             texto: "Escribí un aeropuerto, un VOR o un punto y te lleva hasta ahí en el mapa."),
        Paso(objetivo: "perfil", titulo: "El perfil del vuelo",
             texto: "Muestra cómo subís, volás y bajás. Lo violeta son alturas que la salida o la llegada te piden respetar. Lo gris es la altura mínima segura de la zona.",
             necesitaRuta: true),
        Paso(objetivo: "plan", titulo: "5. Tu plan",
             texto: "Nivel, tiempo, combustible y pesos ya calculados: no hace falta tocar nada. Si algo no entra, por ejemplo demasiado peso, aparece en naranja.",
             desplazar: "plan", necesitaRuta: true),
        Paso(objetivo: "cargar", titulo: "6. Pasarlo a X-Plane",
             texto: "Abrí X-Plane y apretá «Volar en X-Plane»: te pone en el aeropuerto con el combustible y la carga del plan. «Guardar .fms» deja la ruta lista para cargarla en la computadora del avión (FMC).",
             desplazar: "cargar", necesitaRuta: true),
        Paso(objetivo: "guia", titulo: "7. Guía de cabina",
             texto: "Paso a paso, qué tocar en el avión con los números de tu plan. Tildá cada paso cuando lo hagas.",
             desplazar: "guia", necesitaRuta: true),
        Paso(objetivo: "pestanas", titulo: "Las otras pestañas",
             texto: "En «Lugar» ves la ficha del aeropuerto que tocaste en el mapa. En «Pruebas» elegís la carpeta de X-Plane, si Copiloto no la encuentra solo."),
        Paso(objetivo: "chat", titulo: "El chat",
             texto: "Pronto vas a poder pedirle el vuelo con tus palabras desde este botón."),
        Paso(objetivo: nil, titulo: "¡Listo para volar!",
             texto: "Empezá por tu recorrido, a la izquierda. Arriba a la derecha ves si X-Plane está abierto y conectado. Si te perdés, el botón ? vuelve a abrir esta guía."),
    ]

    private(set) var indice: Int?
    var paso: Paso? { indice.map { Self.pasos[$0] } }

    private static let claveVista = "tutorialVisto"
    /// COPILOTO_TUTORIAL=<n> abre la guía en el paso n (para capturas) y no la marca como vista.
    private let pasoDePrueba = ProcessInfo.processInfo.environment["COPILOTO_TUTORIAL"].flatMap { Int($0) }

    /// La primera vez se abre sola (salvo en las capturas de prueba).
    var abrirAlEmpezar: Int? {
        if let pasoDePrueba { return pasoDePrueba }
        let env = ProcessInfo.processInfo.environment
        if env["COPILOTO_RUTA"] != nil || env["COPILOTO_FOTO"] != nil { return nil }
        return UserDefaults.standard.bool(forKey: Self.claveVista) ? nil : 0
    }

    func empezar(en n: Int = 0) {
        withAnimation(.spring(duration: 0.35)) { indice = min(max(0, n), Self.pasos.count - 1) }
    }

    func siguiente() {
        guard let i = indice else { return }
        if i + 1 < Self.pasos.count {
            withAnimation(.spring(duration: 0.35)) { indice = i + 1 }
        } else {
            terminar()
        }
    }

    func atras() {
        guard let i = indice, i > 0 else { return }
        withAnimation(.spring(duration: 0.35)) { indice = i - 1 }
    }

    func terminar() {
        withAnimation(.easeOut(duration: 0.2)) { indice = nil }
        if pasoDePrueba == nil { UserDefaults.standard.set(true, forKey: Self.claveVista) }
    }
}

/// Dónde está cada parte de la ventana que la guía puede iluminar.
struct MarcasTutorial: PreferenceKey {
    static var defaultValue: [String: Anchor<CGRect>] { [:] }
    static func reduce(value: inout [String: Anchor<CGRect>], nextValue: () -> [String: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Marca esta vista para que la guía la pueda iluminar.
    func marcaTutorial(_ id: String) -> some View {
        anchorPreference(key: MarcasTutorial.self, value: .bounds) { [id: $0] }
    }
}

/// La capa oscura con el hueco iluminado y el globo que explica.
struct CapaTutorial: View {
    let paso: TutorialModel.Paso
    let numero: Int
    let total: Int
    let marco: CGRect?
    let tamano: CGSize
    let buscando: Bool
    let siguiente: () -> Void
    let atras: () -> Void
    let cerrar: () -> Void

    @State private var altoGlobo: CGFloat = 190
    private let anchoGlobo: CGFloat = 310

    private var hueco: CGRect? {
        guard let marco else { return nil }
        let visible = CGRect(origin: .zero, size: tamano).insetBy(dx: 4, dy: 4)
        let r = marco.insetBy(dx: -6, dy: -6).intersection(visible)
        return r.isNull || r.width < 10 || r.height < 10 ? nil : r
    }

    var body: some View {
        let hueco = hueco
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.45)
                .mask {
                    ZStack {
                        Rectangle()
                        if let hueco {
                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                .frame(width: hueco.width, height: hueco.height)
                                .position(x: hueco.midX, y: hueco.midY)
                                .blendMode(.destinationOut)
                        }
                    }
                    .compositingGroup()
                }
                .contentShape(Rectangle())
                .onTapGesture {}
            if let hueco {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 2.5)
                    .frame(width: hueco.width, height: hueco.height)
                    .position(x: hueco.midX, y: hueco.midY)
                    .allowsHitTesting(false)
            }
            globo
                .frame(width: anchoGlobo)
                .background(GeometryReader { g in
                    Color.clear
                        .onAppear { altoGlobo = g.size.height }
                        .onChange(of: g.size.height) { _, alto in altoGlobo = alto }
                })
                .offset(x: lugarDelGlobo(hueco).x, y: lugarDelGlobo(hueco).y)
        }
        .frame(width: tamano.width, height: tamano.height, alignment: .topLeading)
    }

    private var globo: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Paso \(numero) de \(total)")
                    .font(Estilo.clave.monospacedDigit())
                    .foregroundStyle(.secondary)
                Spacer()
                Button(action: cerrar) {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .semibold))
                }
                .buttonStyle(.borderless)
                .keyboardShortcut(.cancelAction)
                .help("Cerrar la guía (Esc)")
            }
            BarraFina(fraccion: Double(numero) / Double(total), alto: 3)
            Text(paso.titulo).font(.system(size: 17, weight: .bold))
            Text(paso.texto)
                .font(.system(size: 13))
                .fixedSize(horizontal: false, vertical: true)
            if buscando {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Busco una ruta de ejemplo…").font(Estilo.clave).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 8) {
                if numero == 1 {
                    Button("Ahora no", action: cerrar).buttonStyle(.link)
                }
                Spacer()
                if numero > 1 {
                    Button("Atrás", action: atras)
                }
                Button(numero == 1 ? "Empezar" : (numero == total ? "Listo" : "Siguiente"), action: siguiente)
                    .buttonStyle(.borderedProminent)
            }
            .padding(.top, 2)
        }
        .padding(16)
        .background(Estilo.tarjeta, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Estilo.borde))
        .shadow(color: .black.opacity(0.25), radius: 18, y: 6)
    }

    /// Arriba a la izquierda del globo: al lado del hueco donde entre (derecha, izquierda, abajo, arriba) o adentro.
    private func lugarDelGlobo(_ hueco: CGRect?) -> CGPoint {
        let ancho = anchoGlobo, alto = altoGlobo, borde: CGFloat = 10, separacion: CGFloat = 16
        func x(_ v: CGFloat) -> CGFloat { min(max(borde, v), max(borde, tamano.width - ancho - borde)) }
        func y(_ v: CGFloat) -> CGFloat { min(max(borde, v), max(borde, tamano.height - alto - borde)) }
        guard let h = hueco else {
            return CGPoint(x: x((tamano.width - ancho) / 2), y: y((tamano.height - alto) / 2))
        }
        if h.maxX + separacion + ancho <= tamano.width - borde {
            return CGPoint(x: h.maxX + separacion, y: y(h.minY))
        }
        if h.minX - separacion - ancho >= borde {
            return CGPoint(x: h.minX - separacion - ancho, y: y(h.minY))
        }
        if h.maxY + separacion + alto <= tamano.height - borde {
            return CGPoint(x: x(h.midX - ancho / 2), y: h.maxY + separacion)
        }
        if h.minY - separacion - alto >= borde {
            return CGPoint(x: x(h.midX - ancho / 2), y: h.minY - separacion - alto)
        }
        return CGPoint(x: x(h.midX - ancho / 2), y: y(h.midY - alto / 2))
    }
}
