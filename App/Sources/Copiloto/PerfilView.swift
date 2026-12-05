import Charts
import PlanEngine
import SwiftUI

/// Perfil vertical del vuelo: ascenso hasta el TOC, crucero y descenso desde el TOD.
/// Las restricciones de la salida y la llegada van en violeta.
struct PerfilView: View {
    let plan: FlightPlanResult
    /// Dónde va el avión ahora (NM desde la salida y altura), si X-Plane está conectado.
    var avion: (distanciaNm: Double, alturaFt: Double)? = nil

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

    /// Qué puntos llevan nombre sin que se pisen: siempre los extremos, TOC y TOD;
    /// después los que tienen restricción y el resto, si queda lugar.
    static func etiquetasVisibles(_ perfil: [ProfilePoint], separacionNm: Double) -> Set<Int> {
        var elegidos: [(Int, Double)] = []
        func libre(_ d: Double) -> Bool { !elegidos.contains { abs($0.1 - d) < separacionNm } }
        let orden: [(ProfilePoint) -> Bool] = [
            { $0.kind == .origin || $0.kind == .destination },
            { $0.kind == .topOfClimb || $0.kind == .topOfDescent },
            { $0.restriction != nil },
            { $0.kind == .waypoint },
        ]
        for regla in orden {
            for (i, p) in perfil.enumerated() where regla(p) && !elegidos.contains(where: { $0.0 == i }) {
                if p.kind == .origin || p.kind == .destination || p.kind == .topOfClimb || p.kind == .topOfDescent || libre(p.distanceNm) {
                    elegidos.append((i, p.distanceNm))
                }
            }
        }
        return Set(elegidos.map(\.0))
    }

    private var grafico: some View {
        let linea = Array(plan.profile.enumerated())
        let marcas = plan.profile.enumerated().filter { $0.element.kind != .bend }
        let conNombre = Self.etiquetasVisibles(plan.profile, separacionNm: plan.distanceNm / 30)
        return Chart {
            ForEach(linea, id: \.offset) { _, p in
                TramoPerfil(punto: p)
            }
            ForEach(marcas, id: \.offset) { i, p in
                MarcaPerfil(punto: p, conNombre: conNombre.contains(i))
            }
            if let avion {
                PointMark(x: .value("Distancia", min(max(0, avion.distanciaNm), plan.distanceNm)), y: .value("Altitud", avion.alturaFt))
                    .symbol { Image(systemName: "airplane").font(.system(size: 13, weight: .bold)).foregroundStyle(.orange) }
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
    let conNombre: Bool

    private var clave: Bool { punto.kind == .topOfClimb || punto.kind == .topOfDescent }
    private var color: Color { clave ? .orange : (punto.restriction == nil ? .accentColor : .purple) }
    private var tamano: CGFloat { clave ? 45 : (punto.restriction == nil ? 16 : 30) }

    var body: some ChartContent {
        PointMark(x: .value("Distancia", punto.distanceNm), y: .value("Altitud", punto.altitudeFt))
            .symbol(punto.restriction == nil ? BasicChartSymbolShape.circle : BasicChartSymbolShape.diamond)
            .symbolSize(tamano)
            .foregroundStyle(color)
            .annotation(position: clave ? .bottom : .top, spacing: 2) {
                if conNombre { Etiqueta(punto: punto, clave: clave) }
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
