import SwiftUI

/// Panel con las cuatro pruebas de la fase 0.
struct PruebasView: View {
    @Environment(PruebasModel.self) private var pruebas

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Pruebas de la fase 0")
                    .font(.title3.weight(.semibold))
                Text("Si las cuatro dan OK, la base está lista para empezar la fase 1.")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                Tarjeta(numero: 1, titulo: "Datos de navegación", estado: pruebas.datos) {
                    if let carpeta = pruebas.carpetaXPlane {
                        Text(carpeta.path)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .truncationMode(.middle)
                    }
                    HStack {
                        Button("Elegir carpeta…") { pruebas.elegirCarpeta() }
                        Button("Leer datos") { pruebas.leerDatos() }
                            .disabled(pruebas.carpetaXPlane == nil)
                            .keyboardShortcut("r")
                    }
                }

                Tarjeta(numero: 2, titulo: "Conexión con X-Plane", estado: pruebas.conexion) {
                    HStack {
                        if pruebas.conectado {
                            Button("Desconectar") { pruebas.desconectar() }
                        } else {
                            Button("Conectar") { pruebas.conectar() }
                        }
                    }
                }

                Tarjeta(numero: 3, titulo: "IA con tu plan de Claude", estado: .pendiente("Se prueba desde la Terminal con el puente de IA.")) {
                    Text(PruebasModel.comandoIA)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                    Button("Copiar comando") { pruebas.copiarComandoIA() }
                }

                Tarjeta(numero: 4, titulo: "Mapa", estado: .ok("Si ves la ruta SABE → SACO, anda", [
                    "Probá las capas y el modo claro y oscuro.",
                ])) {
                    EmptyView()
                }
            }
            .padding(16)
        }
        .background(.background.secondary)
    }
}

private struct Tarjeta<Acciones: View>: View {
    let numero: Int
    let titulo: String
    let estado: EstadoPrueba
    @ViewBuilder let acciones: Acciones

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                icono
                Text("\(numero). \(titulo)").font(.headline)
            }
            switch estado {
            case .pendiente(let texto), .enCurso(let texto):
                Text(texto).font(.callout).foregroundStyle(.secondary)
            case .ok(let texto, let detalle):
                Text(texto).font(.callout.weight(.medium))
                ForEach(detalle, id: \.self) { linea in
                    Text(linea).font(.caption).foregroundStyle(.secondary)
                }
            case .error(let texto):
                Text(texto).font(.callout).foregroundStyle(.red)
            }
            acciones
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.background, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
    }

    @ViewBuilder private var icono: some View {
        switch estado {
        case .pendiente: Image(systemName: "circle").foregroundStyle(.secondary)
        case .enCurso: ProgressView().controlSize(.small)
        case .ok: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .error: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
        }
    }
}
