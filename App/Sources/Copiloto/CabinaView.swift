import SwiftUI

/// Capas del mapa que se pueden prender y apagar.
struct Capas: Equatable {
    var ruta = true
    var puntos = true
    var avion = true
    var relieve = false
}

/// La ventana principal, con la estructura "Cabina": chat a la izquierda, mapa al centro
/// y, en esta fase, el panel de pruebas a la derecha (después ahí va el plan de vuelo).
struct CabinaView: View {
    @State private var capas = Capas()
    @AppStorage("tema") private var tema: Tema = .sistema

    var body: some View {
        HStack(spacing: 0) {
            ChatPanel()
                .frame(width: 290)
            Divider()
            ZStack(alignment: .topLeading) {
                MapaView(capas: capas)
                CapasPanel(capas: $capas)
                    .padding(12)
            }
            Divider()
            PruebasView()
                .frame(width: 360)
        }
        .navigationTitle("Copiloto")
        .navigationSubtitle("Fase 0 · pruebas de concepto")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Picker("Tema", selection: $tema) {
                    ForEach(Tema.allCases) { Text($0.nombre).tag($0) }
                }
                .pickerStyle(.segmented)
                .help("Modo claro, oscuro o el de la Mac")
            }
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

/// Botones flotantes para las capas del mapa.
private struct CapasPanel: View {
    @Binding var capas: Capas

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Capas").font(.caption).foregroundStyle(.secondary)
            Toggle("Ruta", isOn: $capas.ruta)
            Toggle("Puntos", isOn: $capas.puntos)
            Toggle("Avión", isOn: $capas.avion)
            Toggle("Relieve", isOn: $capas.relieve)
        }
        .toggleStyle(.checkbox)
        .font(.callout)
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
    }
}
