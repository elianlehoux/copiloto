import PlanEngine
import SwiftUI

/// Guía de cabina paso a paso con los valores del plan. Cada paso se puede tachar.
struct TarjetaGuia: View {
    let secciones: [GuideSection]
    let avion: String
    @State private var hechos: Set<String> = []
    @State private var abiertas: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Guía de cabina del \(avion)", systemImage: "checklist")
                    .font(.headline)
                Spacer()
                if !hechos.isEmpty {
                    Button("Empezar de nuevo") { hechos = [] }
                        .controlSize(.small)
                        .buttonStyle(.borderless)
                }
            }
            Text("Los valores son los de tu plan. Tocá cada paso cuando lo hagas.")
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(secciones) { seccion in
                DisclosureGroup(isExpanded: abierta(seccion.id)) {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(Array(seccion.steps.enumerated()), id: \.offset) { i, paso in
                            FilaPaso(paso: paso, hecho: hechos.contains("\(seccion.id)|\(i)"))
                                .contentShape(Rectangle())
                                .onTapGesture { alternar("\(seccion.id)|\(i)") }
                        }
                    }
                    .padding(.top, 4)
                } label: {
                    let total = seccion.steps.count
                    let listos = (0..<total).filter { hechos.contains("\(seccion.id)|\($0)") }.count
                    HStack {
                        Label(seccion.title, systemImage: seccion.symbol)
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(listos == total ? "listo" : "\(listos)/\(total)")
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(listos == total ? Color.green : Color.secondary)
                    }
                }
            }
            Text("Velocidades aproximadas, al nivel del mar. Es para practicar en X-Plane, no para volar de verdad.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
        .onAppear {
            // En las capturas de prueba (COPILOTO_VER=guia) se abre todo.
            if ProcessInfo.processInfo.environment["COPILOTO_VER"] == "guia" {
                abiertas = Set(secciones.map(\.id))
            } else if abiertas.isEmpty, let primera = secciones.first {
                abiertas = [primera.id]
            }
        }
    }

    private func abierta(_ id: String) -> Binding<Bool> {
        Binding(get: { abiertas.contains(id) }, set: { if $0 { abiertas.insert(id) } else { abiertas.remove(id) } })
    }

    private func alternar(_ clave: String) {
        if hechos.contains(clave) { hechos.remove(clave) } else { hechos.insert(clave) }
    }
}

private struct FilaPaso: View {
    let paso: GuideStep
    let hecho: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: hecho ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(hecho ? Color.green : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                let largo = (paso.value?.count ?? 0) > 11
                HStack(alignment: .firstTextBaseline) {
                    Text(paso.text)
                        .font(.callout)
                        .strikethrough(hecho, color: .secondary)
                        .foregroundStyle(hecho ? .secondary : .primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 6)
                    if let valor = paso.value, !largo { Valor(texto: valor) }
                }
                if let valor = paso.value, largo { Valor(texto: valor) }
                if let detalle = paso.detail {
                    Text(detalle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }
}

private struct Valor: View {
    let texto: String

    var body: some View {
        Text(texto)
            .font(.system(.callout, design: .monospaced).weight(.semibold))
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
            .textSelection(.enabled)
    }
}
