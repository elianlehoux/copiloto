<div align="center">

<img src="docs/marca/logo-256.png" width="128" alt="Logo de Copiloto">

# Copiloto

**Planes de vuelo para X-Plane 12, armados como en la vida real.**<br>
Una app nativa de Mac que arma la ruta, calcula el plan, lo carga en el simulador y te explica cada paso.

![macOS 14+](https://img.shields.io/badge/macOS-14%2B-000?logo=apple)
![Swift](https://img.shields.io/badge/Swift-SwiftUI%20%2B%20MapKit-F05138?logo=swift&logoColor=white)
![X-Plane 12](https://img.shields.io/badge/X--Plane-12-1E5BD8)
![Licencia MIT](https://img.shields.io/badge/licencia-MIT-green)

</div>

![Ruta automática de Córdoba a Paraná por aerovías](docs/capturas/ruta-automatica.jpg)

## Qué hace

**Armá tu recorrido.** Elegís de dónde salís y adónde vas, y sumás todos los puntos que quieras en el medio: aeródromos (con su designador ANAC, como `VIC`), VOR, puntos de las cartas o coordenadas propias (`3235S06011W`). También podés tocarlos directo en el mapa. Cada cambio rearma la ruta al instante.

**Automática o manual.**
- *Automática* busca el camino por aerovías con la salida (SID) y la llegada (STAR) publicadas, y propone hasta tres alternativas.
- *Manual* va directo de punto a punto, como una navegación a la estima, para practicar o aprender a armarla a mano.

**Tramo por tramo.** Cada tramo con su aerovía o DCT, el rumbo magnético, la distancia y el total acumulado, como en un plan de navegación de papel.

**El plan completo.** Nivel de crucero según la regla semicircular, tiempo de vuelo con el viento en altura, combustible (viaje, alternativo, reserva y contingencia), pesos de despegue y aterrizaje contra los máximos del avión, y el perfil vertical con las restricciones de altura y la altura mínima de la zona.

![Perfil vertical de Mendoza a Santiago](docs/capturas/perfil-mendoza-santiago.png)

**De la app al simulador.**
- *Volar en X-Plane* te pone en el puesto con el combustible y la carga del plan.
- *Guardar .fms* deja la ruta lista para el FMC del 737, el G1000 o el GPS.
- La *guía de cabina* te dice qué tocar en el avión, paso a paso, con los números de tu plan.
- Con X-Plane abierto ves el avión en vivo sobre el mapa y el perfil.

**Pensado para Argentina.** Los aeródromos chicos aparecen con el nombre y el designador oficial de la ANAC en lugar de los códigos de X-Plane (Victoria es `VIC`, no `SA1W`).

![Ruta manual de Córdoba a Paraná pasando por Rafaela](docs/capturas/ruta-manual.jpg)

## Instalación

Necesitás una Mac con Apple Silicon y macOS 14 o más nuevo, las Command Line Tools de Apple y X-Plane 12. No hace falta Xcode ni cuenta de desarrollador.

```sh
xcode-select --install          # si todavía no tenés las Command Line Tools
git clone https://github.com/elianlehoux/copiloto.git
cd copiloto
./scripts/armar-app.sh
open build/Copiloto.app
```

Si Copiloto no encuentra tu X-Plane, elegí la carpeta en la pestaña *Pruebas*. Para cargar vuelos desde la app hace falta X-Plane 12.1.1 o más nuevo (Web API), y para iniciarlos, 12.4 o más nuevo.

## Cómo está hecho

| Carpeta | Qué hay |
|---|---|
| `App/` | La app de Mac en SwiftUI y MapKit. Se compila con `swift build`, sin Xcode. |
| `Packages/CopilotoKit/` | El núcleo sin interfaz: lectura de los datos de X-Plane (`NavData`), índice de búsqueda (`NavIndex`), rutas por aerovías (`RouteEngine`), plan de vuelo (`PlanEngine`), clima (`Weather`) y conexión con el simulador (`XPlaneBridge`). |
| `ai-bridge/` | Puente de IA con el Claude Agent SDK, para pedirle el vuelo con tus palabras (en camino). |
| `scripts/` | Armar la app, actualizar los datos de la ANAC y probar sin abrir el simulador. |
| `docs/` | Notas de cada fase. |

Las rutas y los planes se calculan sin IA, con los datos de navegación que trae tu X-Plane (`earth_nav.dat`, `earth_fix.dat`, `earth_awy.dat`, `apt.dat` y los CIFP).

```sh
swift test --package-path Packages/CopilotoKit                 # pruebas del núcleo
swift run --package-path Packages/CopilotoKit xpcheck xplane   # hablar con X-Plane abierto
python3 scripts/xp-falso.py                                    # un X-Plane de mentira para probar
python3 scripts/actualizar-anac.py                             # bajar la lista oficial de aeródromos
```

## Aviso

Copiloto es para simulación. Los datos y cálculos son aproximados y no sirven para volar de verdad.

## Licencia

[MIT](LICENSE) © 2026 Elián Lehoux
