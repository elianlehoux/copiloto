import Charts
import PlanEngine
import SwiftUI

/// Perfil vertical del vuelo: ascenso hasta el TOC, crucero y descenso desde el TOD.
/// Las restricciones de la salida y la llegada van en violeta.
struct PerfilView: View {
    let plan: FlightPlanResult

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label("Perfil vertical", systemImage: "chart.line.uptrend.xyaxis")
                    .font(.caption.weight(.semibold))
                Spacer()
                Text("TOC a \(Int(plan.topOfClimbNm)) NM de la salida · TOD a \(Int(plan.topOfDescentNm)) NM del destino")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            grafico
        }
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }

    private var grafico: some View {
        let linea = Array(plan.profile.enumerated())
        let marcas = plan.profile.enumerated().filter { $0.element.kind != .bend }
        return Chart {
            ForEach(linea, id: \.offset) { _, p in
                TramoPerfil(punto: p)
            }
            ForEach(marcas, id: \.offset) { _, p in
                MarcaPerfil(punto: p)
            }
        }
        .chartYScale(domain: 0...(Double(plan.geometry.cruiseFt) * 1.3 + 500))
        .chartXScale(domain: 0...max(1, plan.distanceNm))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 6)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let nm = value.as(Double.self) { Text("\(Int(nm)) NM") }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let ft = value.as(Double.self) {
                        Text(ft >= 10_000 ? "FL\(Int(ft / 100))" : "\(Int(ft)) ft")
                    }
                }
            }
        }
    }
}

/// Área y línea del perfil.
private struct TramoPerfil: ChartContent {
    let punto: ProfilePoint

    var body: some ChartContent {
        AreaMark(x: .value("Distancia", punto.distanceNm), y: .value("Altitud", punto.altitudeFt))
            .foregroundStyle(LinearGradient(colors: [Color.accentColor.opacity(0.35), Color.accentColor.opacity(0.04)],
                                            startPoint: .top, endPoint: .bottom))
            .interpolationMethod(.linear)
        LineMark(x: .value("Distancia", punto.distanceNm), y: .value("Altitud", punto.altitudeFt))
            .foregroundStyle(Color.accentColor)
            .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            .interpolationMethod(.linear)
    }
}

/// Un punto con nombre: TOC/TOD en naranja, restricciones en violeta.
private struct MarcaPerfil: ChartContent {
    let punto: ProfilePoint

    private var clave: Bool { punto.kind == .topOfClimb || punto.kind == .topOfDescent }
    private var color: Color { clave ? .orange : (punto.restriction == nil ? .accentColor : .purple) }
    private var tamano: CGFloat { clave ? 45 : (punto.restriction == nil ? 16 : 30) }

    var body: some ChartContent {
        PointMark(x: .value("Distancia", punto.distanceNm), y: .value("Altitud", punto.altitudeFt))
            .symbol(punto.restriction == nil ? BasicChartSymbolShape.circle : BasicChartSymbolShape.diamond)
            .symbolSize(tamano)
            .foregroundStyle(color)
            .annotation(position: clave ? .bottom : .top, spacing: 2) {
                Etiqueta(punto: punto, clave: clave)
            }
    }
}

private struct Etiqueta: View {
    let punto: ProfilePoint
    let clave: Bool

    var body: some View {
        VStack(spacing: 0) {
            Text(punto.label)
                .font(.system(size: clave ? 9 : 8, weight: clave ? .bold : .medium, design: .rounded))
                .foregroundStyle(clave ? Color.orange : Color.secondary)
            if let r = punto.restriction {
                Text(r)
                    .font(.system(size: 7, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.purple)
            }
        }
    }
}
