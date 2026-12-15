import SwiftUI

/// Modo de color: claro u oscuro.
enum Tema: String, CaseIterable, Identifiable {
    case claro
    case oscuro

    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .claro: return "Claro"
        case .oscuro: return "Oscuro"
        }
    }

    var colorScheme: ColorScheme {
        switch self {
        case .claro: return .light
        case .oscuro: return .dark
        }
    }
}
