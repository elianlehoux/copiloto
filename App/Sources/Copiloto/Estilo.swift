import AppKit
import SwiftUI

/// Estilo «Nítido» del panel: tarjetas blancas sobre gris claro, con su versión oscura.
enum Estilo {
    private static func color(claro: NSColor, oscuro: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { apariencia in
            apariencia.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? oscuro : claro
        })
    }

    private static func rgb(_ r: Int, _ g: Int, _ b: Int) -> NSColor {
        NSColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: 1)
    }

    /// Detrás de las tarjetas.
    static let fondo = color(claro: rgb(242, 242, 247), oscuro: NSColor(white: 0.11, alpha: 1))
    static let tarjeta = color(claro: .white, oscuro: NSColor(white: 0.17, alpha: 1))
    /// Cajitas dentro de una tarjeta (datos, campos).
    static let relleno = color(claro: rgb(247, 247, 250), oscuro: NSColor(white: 0.215, alpha: 1))
    static let borde = color(claro: rgb(229, 229, 234), oscuro: NSColor(white: 1, alpha: 0.09))
    static let linea = color(claro: rgb(238, 238, 242), oscuro: NSColor(white: 1, alpha: 0.07))
    static let chip = color(claro: rgb(240, 240, 245), oscuro: NSColor(white: 1, alpha: 0.08))

    static let titulo = Font.system(size: 15, weight: .bold)
    static let clave = Font.system(size: 11)
    static let valor = Font.system(size: 17, weight: .semibold).monospacedDigit()
}

extension View {
    /// Una tarjeta del panel: blanca, borde fino y una sombra apenas visible.
    func tarjeta() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Estilo.tarjeta, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Estilo.borde))
            .shadow(color: .black.opacity(0.05), radius: 1.5, y: 1)
    }

    /// Una cajita gris dentro de una tarjeta.
    func cajita() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(Estilo.relleno, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// Título de una tarjeta, con algo opcional a la derecha.
struct TituloTarjeta<Extra: View>: View {
    let texto: String
    @ViewBuilder var extra: Extra

    var body: some View {
        HStack(alignment: .center) {
            Text(texto).font(Estilo.titulo)
            Spacer(minLength: 8)
            extra
        }
    }
}

extension TituloTarjeta where Extra == EmptyView {
    init(_ texto: String) {
        self.texto = texto
        self.extra = EmptyView()
    }
}

/// Rótulo chico en mayúsculas entre tarjetas («RUTAS»).
struct RotuloSeccion: View {
    let texto: String

    var body: some View {
        Text(texto.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(0.7)
            .foregroundStyle(.secondary)
            .padding(.leading, 4)
    }
}

/// Un dato con su nombre arriba: «Nivel / FL360».
struct Dato: View {
    let titulo: String
    let valor: String
    var detalle: String? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(titulo).font(Estilo.clave).foregroundStyle(.secondary)
            Text(valor).font(Estilo.valor).lineLimit(1).minimumScaleFactor(0.8)
            if let detalle {
                Text(detalle).font(Estilo.clave).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Etiqueta gris chiquita («Salida ATOV3B»).
struct Chip: View {
    let texto: String

    var body: some View {
        Text(texto)
            .font(.system(size: 11))
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Estilo.chip, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }
}

/// Barra de progreso fina (pesos, guía).
struct BarraFina: View {
    let fraccion: Double
    var color: Color = .accentColor
    var alto: CGFloat = 6

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Estilo.borde)
                Capsule().fill(color).frame(width: g.size.width * min(1, max(0, fraccion)))
            }
        }
        .frame(height: alto)
    }
}
