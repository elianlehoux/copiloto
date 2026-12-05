import SwiftUI

/// Modo de color: claro, oscuro o el que use la Mac.
enum Tema: String, CaseIterable, Identifiable {
    case sistema
    case claro
    case oscuro

    var id: String { rawValue }

    var nombre: String {
        switch self {
        case .sistema: return "Sistema"
        case .claro: return "Claro"
        case .oscuro: return "Oscuro"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .sistema: return nil
        case .claro: return .light
        case .oscuro: return .dark
        }
    }
}
