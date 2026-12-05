import Charts
import PlanEngine
import SwiftUI

/// Perfil vertical del vuelo: ascenso hasta el TOC, crucero y descenso desde el TOD.
struct PerfilView: View {
    let plan: FlightPlanResult

    var body: some View {
        let puntos = Array(plan.profile.enumerated())
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label("Perfil vertical", systemImage: "chart.line.uptrend.xyaxis")
                    .font(.caption.weight(.semibold))
                Spacer()
                Text("TOC a \(Int(plan.topOfClimbNm)) NM de la salida · TOD a \(Int(plan.topOfDescentNm)) NM del destino")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Chart {
                ForEach(puntos, id: \.offset) { _, p in
                    AreaMark(x: .value("Distancia", p.distanceNm), y: .value("Altitud", p.altitudeFt))
                        .foregroundStyle(LinearGradient(colors: [Color.accentColor.opacity(0.35), Color.accentColor.opacity(0.04)],
                                                        startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.linear)
                    LineMark(x: .value("Distancia", p.distanceNm), y: .value("Altitud", p.altitudeFt))
                        .foregroundStyle(Color.accentColor)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                        .interpolationMethod(.linear)
                }
                ForEach(puntos.filter { $0.element.kind != .bend }, id: \.offset) { _, p in
                    let clave = p.kind == .topOfClimb || p.kind == .topOfDescent
                    PointMark(x: .value("Distancia", p.distanceNm), y: .value("Altitud", p.altitudeFt))
                        .symbol(p.restriction == nil ? .circle : .diamond)
                        .symbolSize(clave ? 45 : (p.restriction == nil ? 16 : 30))
                        .foregroundStyle(clave ? Color.orange : (p.restriction == nil ? Color.accentColor : Color.purple))
                        .annotation(position: clave ? .bottom : .top, spacing: 2) {
                            VStack(spacing: 0) {
                                Text(p.label)
                                    .font(.system(size: clave ? 9 : 8, weight: clave ? .bold : .medium, design: .rounded))
                                    .foregroundStyle(clave ? Color.orange : Color.secondary)
                                if let r = p.restriction {
                                    Text(r)
                                        .font(.system(size: 7, weight: .semibold, design: .rounded))
                                        .foregroundStyle(Color.purple)
                                }
                            }
                        }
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
        .padding(10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
    }
}
