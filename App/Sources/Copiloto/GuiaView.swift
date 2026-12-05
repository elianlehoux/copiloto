import PlanEngine
import SwiftUI

/// Guía de cabina paso a paso con los valores del plan. Cada paso se puede tachar.
struct TarjetaGuia: View {
    let secciones: [GuideSection]
    let avion: String
    @State private var hechos: Set<String> = []
    @State private var abiertas: Set<String> = []

    private var totalPasos: Int { secciones.reduce(0) { $0 + $1.steps.count } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TituloTarjeta(texto: "Guía de cabina del \(avion)") {
                Text("\(hechos.count) de \(totalPasos) pasos")
                    .font(Estilo.clave.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            BarraFina(fraccion: Double(hechos.count) / Double(max(1, totalPasos)), alto: 4)
            HStack {
                Text("Los valores son los de tu plan. Tocá cada paso cuando lo hagas.")
                    .font(Estilo.clave)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                if !hechos.isEmpty {
                    Button("Empezar de nuevo") { hechos = [] }
                        .buttonStyle(.link)
                        .font(Estilo.clave)
                }
            }
            VStack(spacing: 0) {
                ForEach(Array(secciones.enumerated()), id: \.element.id) { n, seccion in
                    if n > 0 { Rectangle().fill(Estilo.linea).frame(height: 1) }
                    encabezado(seccion)
                    if abiertas.contains(seccion.id) {
                        VStack(alignment: .leading, spacing: 10) {
                            ForEach(Array(seccion.steps.enumerated()), id: \.offset) { i, paso in
                                FilaPaso(paso: paso, hecho: hechos.contains("\(seccion.id)|\(i)"))
                                    .contentShape(Rectangle())
                                    .onTapGesture { alternar("\(seccion.id)|\(i)") }
                            }
                        }
                        .cajita()
                        .padding(.bottom, 8)
                    }
                }
            }
            Text("Velocidades aproximadas, al nivel del mar. Es para practicar en X-Plane, no para volar de verdad.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .tarjeta()
        .onAppear {
            // En las capturas de prueba (COPILOTO_VER=guia) se abre todo.
            if ProcessInfo.processInfo.environment["COPILOTO_VER"] == "guia" {
                abiertas = Set(secciones.map(\.id))
            } else if abiertas.isEmpty, let primera = secciones.first {
                abiertas = [primera.id]
            }
        }
    }

    private func encabezado(_ seccion: GuideSection) -> some View {
        let total = seccion.steps.count
        let listos = (0..<total).filter { hechos.contains("\(seccion.id)|\($0)") }.count
        let abierta = abiertas.contains(seccion.id)
        return Button {
            withAnimation(.easeOut(duration: 0.15)) {
                if abierta { abiertas.remove(seccion.id) } else { abiertas.insert(seccion.id) }
            }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: seccion.symbol)
                    .font(.system(size: 12))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 18)
                Text(seccion.title)
                    .font(.system(size: 13, weight: abierta ? .semibold : .regular))
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 6)
                Text(listos == total ? "listo" : "\(listos)/\(total)")
                    .font(Estilo.clave.monospacedDigit())
                    .foregroundStyle(listos == total ? Color.green : Color.secondary)
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(abierta ? 90 : 0))
            }
            .padding(.vertical, 9)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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
                        .font(.system(size: 13))
                        .strikethrough(hecho, color: .secondary)
                        .foregroundStyle(hecho ? .secondary : .primary)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 6)
                    if let valor = paso.value, !largo { Valor(texto: valor) }
                }
                if let valor = paso.value, largo { Valor(texto: valor) }
                if let detalle = paso.detail {
                    Text(detalle)
                        .font(Estilo.clave)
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
            .font(.system(size: 12, weight: .semibold, design: .monospaced))
            .foregroundStyle(Color.accentColor)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 5))
            .textSelection(.enabled)
    }
}
