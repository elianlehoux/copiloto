import AppKit
import SwiftUI

@main
struct CopilotoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var pruebas = PruebasModel()
    @State private var nav = NavegacionModel()
    @State private var ruta = RutaModel()
    @State private var enVivo = EnVivoModel()
    @AppStorage("tema") private var tema: Tema = .sistema

    var body: some Scene {
        WindowGroup("Copiloto") {
            CabinaView()
                .environment(pruebas)
                .environment(nav)
                .environment(ruta)
                .environment(enVivo)
                .preferredColorScheme(tema.colorScheme)
                .frame(minWidth: 1100, minHeight: 700)
        }
        .defaultSize(width: 1440, height: 900)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Si se abre con `swift run` no es un .app: la traemos al frente igual.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
