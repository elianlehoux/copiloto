# Fase 3: cargar en X-Plane

Estado al 5 de diciembre de 2026, 8 AM. Todo funciona sin IA.

| Parte | Dónde | Estado |
|---|---|---|
| Exportar el plan a .fms v11 (FMC y G1000) | `RouteEngine/FMSFile.swift` | ✅ falta probarlo en el FMC |
| "Volar en X-Plane": avión en el puesto con combustible por tanque y carga | `XPlaneBridge/FlightStart.swift` | 🟡 probado contra un X-Plane falso; falta el real |
| Estado de X-Plane en la barra (se conecta solo) | `App/.../EnVivoModel.swift` | ✅ con el X-Plane falso |
| Avión en vivo en el mapa y en el perfil vertical | `MapaView.swift`, `PerfilView.swift` | ✅ con el X-Plane falso |
| Próximo punto, lo que falta, desvío lateral, alto/bajo respecto del perfil | `RouteEngine/RouteProgress.swift` | ✅ |
| Guía de cabina paso a paso con los valores del plan (737, A330, Cessna) | `PlanEngine/CockpitGuide.swift`, `ReferenceSpeeds.swift` | 🟡 los pasos del 737 siguen el manual del FMS de X-Plane: confirmar en el simulador |
| Altitud de transición desde los CIFP (3.000 ft en Argentina) | `NavData/Procedures.swift` | ✅ |

99 pruebas automáticas.

## Probar sin abrir X-Plane

`python3 scripts/xp-falso.py` contesta como la Web API en localhost:8086 y mueve un avión de ATOVO a ASISA.
Cerralo antes de abrir el X-Plane de verdad (usan el mismo puerto).

## Falta

- Probar con X-Plane abierto (con la Mac en silencio): el .fms en el FMC del 737, "Volar en X-Plane" y la guía.
- Confirmar los nombres de teclas y páginas del FMC del 737 de X-Plane 12 y ajustar la guía.
- Velocidades V1/VR/V2 y VREF: son aproximadas por peso; calibrar con vuelos.
