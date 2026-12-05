# Fase 3: cargar en X-Plane

Estado al 5 de diciembre de 2026, mediodía. Todo funciona sin IA. Probado con X-Plane 12.4.4 real.

| Parte | Dónde | Estado |
|---|---|---|
| Exportar el plan a .fms v11 (FMC y G1000) | `RouteEngine/FMSFile.swift` | ✅ SABE→SACO entra al FMC del 737 sin discontinuidades: SID ATOV3B.ATOVO, UW5, STAR ASIS1X, RNV05, 421 NM |
| "Volar en X-Plane": avión en el puesto con combustible por tanque y carga | `XPlaneBridge/FlightStart.swift` | ✅ 737 en SABE puesto 12 con 5.330 kg, clima de X-Plane sin lluvia, sin cierres |
| Estado de X-Plane en la barra (se conecta solo) | `App/.../EnVivoModel.swift` | ✅ con el X-Plane real |
| Avión en vivo en el mapa y en el perfil vertical | `MapaView.swift`, `PerfilView.swift` | ✅ con el X-Plane falso |
| Próximo punto, lo que falta, desvío lateral, alto/bajo respecto del perfil | `RouteEngine/RouteProgress.swift` | ✅ |
| Guía de cabina paso a paso con los valores del plan (737, A330, Cessna) | `PlanEngine/CockpitGuide.swift`, `ReferenceSpeeds.swift` | ✅ pasos del FMC del 737 probados en el simulador: CO ROUTE LIST, ACT FPLN sin EXEC, DEP ARR con <ACT>, TRANS ALT y CRZ ALT |
| Altitud de transición desde los CIFP (3.000 ft en Argentina) | `NavData/Procedures.swift` | ✅ |
| Ruta a mano en el FMC, tecla por tecla (opción secundaria de la guía) | `CockpitGuide.manualRoute` | ✅ probada en el 737: SABE→SACO 427 NM sin discontinuidades |
| Transición de la aproximación en el .fms (APPTRANS), la que empalma con la llegada | `ProcedureChoice.approachTransition` | ✅ IRETI.RNV05 en SACO, igual que a mano |

110 pruebas automáticas.

## Probar sin abrir X-Plane

`python3 scripts/xp-falso.py` contesta como la Web API en localhost:8086 y mueve un avión de ATOVO a ASISA.
Cerralo antes de abrir el X-Plane de verdad (usan el mismo puerto).

## Probar el FMC sin tocar el simulador

`python3 scripts/cdu.py index ls_1r ls_2l` aprieta teclas del FMC por la Web API y muestra la pantalla.
Así se probó la guía: `ls_1l` carga el plan, `legs`/`next` recorren los puntos, `crz texto:360 ls_1r` pone FL360.

## Lo que se aprendió con el X-Plane real

- El plan aparece en CO ROUTE LIST con el nombre cortado («SABESACO.F»). Al elegirlo queda activo (ACT FPLN) sin EXEC.
- La SID, la transición, la STAR y la aproximación entran con el plan (en DEP ARR dicen <ACT>).
- "360" en CRZ ALT queda FL360. Con TRANS ALT 3000 el límite de velocidad se ve 250/FL100.
- A mano: ORIGIN y DEST en RTE; la pista de salida no se escribe en ORIG RWY (NO ENTRY ALLOWED), se elige en DEP ARR. Aerovías en RTE página 2 (VIA/TO). En ARR conviene elegir primero la aproximación: la lista de llegadas se achica. CLR borra de a una letra; apretado un rato borra todo.
- El FMC muestra las aproximaciones como RNV05, ILS19-X, VDM23-Y, LOC19-Y (en los CIFP: R05, I19-X…).
- La app decía «al releerlo no coincide» al guardar el .fms: comparaba coordenadas con más de 6 decimales. Ahora compara el texto.

## Liviano, lindo y con guía (5-dic)

- Consumo: antes 120–150 % de CPU y picos de 20 GB al prender Aerovías; ahora 1–2 % y ~270 MB, también conectado a X-Plane. Regla: lo que cambia cada segundo (avión, avance) va en vistas chicas encima del mapa y del perfil, nunca adentro del `Map` ni en el body de `CabinaView`. Las aerovías se unen en pocas líneas (`AirwayChains`).
- Diseño «Nítido» (opción A, elegida por Elian): `Estilo.swift` con `tarjeta()`, `cajita()`, `TituloTarjeta`, `Dato`, `Chip`, `BarraFina`.
- Guía de uso (`Tutorial.swift`): 15 pasos que iluminan cada parte. Sale sola la primera vez (`tutorialVisto` en UserDefaults), se abre con el botón ? o Ayuda › Cómo usar Copiloto (⌘?). Si hace falta una ruta, busca una de ejemplo. `COPILOTO_TUTORIAL=<n>` la abre en el paso n sin marcarla como vista.

## Falta

- Volar el SABE→SACO entero siguiendo la guía (despegue, VNAV, aproximación).
- El FMC avisa NAV DATA OUT OF DATE: los datos de fábrica son AIRAC 2406.
- Velocidades V1/VR/V2 y VREF: son aproximadas por peso; calibrar con vuelos.
