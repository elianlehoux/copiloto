# Copiloto X-Plane

App nativa de Mac para armar planes de vuelo profesionales para X-Plane 12, cargarlos en el
simulador y aprender mientras volás. Uso personal.

- Plan de construcción: https://claude.ai/artifact/VwbPyStU3Kgvw2feng38eH
- Bocetos de la interfaz: https://claude.ai/artifact/KaQaPua42XQTYDbkof3dDw

**Estado:** fase 0, pruebas de concepto. Ver [docs/fase-0.md](docs/fase-0.md).

## Estructura

| Carpeta | Qué hay |
|---|---|
| `App/` | La app de Mac (SwiftUI + MapKit). Se compila con `swift build`, sin Xcode. |
| `Packages/CopilotoKit/` | El corazón sin interfaz: lectura de datos de X-Plane (`NavData`), conexión con X-Plane (`XPlaneBridge`) y la herramienta `xpcheck`. Compila también en Linux. |
| `ai-bridge/` | Puente de IA en TypeScript con el Claude Agent SDK, usando el crédito de tu plan. |
| `scripts/` | `armar-app.sh` arma `Copiloto.app` firmada para tu Mac, gratis. |
| `docs/` | Notas de cada fase y cómo trabajamos. |

## Requisitos

- Mac con Apple Silicon y macOS 14 o más nuevo.
- Command Line Tools de Apple (`xcode-select --install`) o Xcode. No hace falta cuenta de desarrollador.
- X-Plane 12 (la Web API necesita 12.1.1 o más nuevo; iniciar vuelos desde la app, 12.4 o más nuevo).
- Para la IA: Node 20+ y Claude Code con sesión iniciada.

## Comandos

```sh
# Pruebas del núcleo
swift test --package-path Packages/CopilotoKit

# Leer los datos de navegación de tu X-Plane
swift run --package-path Packages/CopilotoKit xpcheck datos "$HOME/Library/Application Support/Steam/steamapps/common/X-Plane 12"

# Conectarse con X-Plane abierto
swift run --package-path Packages/CopilotoKit xpcheck xplane

# Abrir la app sin empaquetar
swift run --package-path App

# Armar Copiloto.app
./scripts/armar-app.sh && open build/Copiloto.app
```
