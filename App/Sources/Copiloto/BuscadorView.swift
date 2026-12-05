import NavData
import NavIndex
import SwiftUI

/// Buscador flotante sobre el mapa: código OACI o IATA, radioayuda, punto o nombre.
struct BuscadorView: View {
    @Environment(NavegacionModel.self) private var nav
    @FocusState private var enfocado: Bool

    var body: some View {
        @Bindable var nav = nav
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Buscar aeropuerto, VOR o punto", text: $nav.textoBusqueda)
                    .textFieldStyle(.plain)
                    .focused($enfocado)
                    .onSubmit {
                        if let primero = nav.resultados.first { elegir(primero) }
                    }
                    .onExitCommand { nav.textoBusqueda = "" }
                if !nav.textoBusqueda.isEmpty {
                    Button {
                        nav.textoBusqueda = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                    .help("Borrar")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)

            if !nav.resultados.isEmpty, !nav.textoBusqueda.isEmpty {
                Divider()
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(nav.resultados) { punto in
                            Button { elegir(punto) } label: { FilaResultado(punto: punto) }
                                .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: 320)
            } else if case .armando(let paso) = nav.estado, !nav.textoBusqueda.isEmpty {
                Divider()
                Text("Preparando datos: \(paso)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(10)
            }
        }
        .frame(width: 320)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .shadow(color: .black.opacity(0.12), radius: 6, y: 2)
    }

    private func elegir(_ punto: NavPoint) {
        nav.seleccionar(punto)
        nav.textoBusqueda = ""
        enfocado = false
    }
}

private struct FilaResultado: View {
    let punto: NavPoint
    @State private var encima = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: punto.kind.simbolo)
                .frame(width: 18)
                .foregroundStyle(punto.kind == .airport ? Color.accentColor : .secondary)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(punto.ident).font(.callout.weight(.semibold)).monospaced()
                    Text(punto.kind.nombre).font(.caption2).foregroundStyle(.secondary)
                }
                if !punto.name.isEmpty, punto.name != punto.ident {
                    Text(punto.name.capitalized(with: Locale(identifier: "es")))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            if let detalle = punto.detail, punto.kind != .fix, punto.kind != .terminalFix {
                Text(detalle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(encima ? Color.accentColor.opacity(0.12) : .clear)
        .contentShape(Rectangle())
        .onHover { encima = $0 }
    }
}
