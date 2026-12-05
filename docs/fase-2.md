# Fase 2: motor de planificación

Estado al 5 de diciembre de 2026 (mañana). Todo funciona sin IA.

## Qué hay

| Parte | Dónde | Estado |
|---|---|---|
| Grafo de aerovías con sentido (N/F/B), altas y bajas | `RouteEngine/AirwayGraph.swift` | ✅ 46.860 puntos, 190.058 tramos, se arma en 0,08 s |
| Búsqueda A* con SID y STAR publicadas, 3 alternativas distintas | `RouteEngine/RoutePlanner.swift` | ✅ SABE→SACO: 3 rutas en 10 ms |
| Salida y llegada punto por punto, con restricciones de altura y velocidad (mapa, perfil, tarjeta) | `RouteEngine/ProcedurePath.swift` | ✅ SABE→SACO: EZE19→ATOVO y ASISA→EDNUL (6.000/5.000/4.500 ft o más) |
| Exportar e importar .fms v11 (FMC, G1000) | `RouteEngine/FMSFile.swift` | ✅ se relee igual; falta probarlo en X-Plane |
| Aviones de X-Plane: 737-800, A330-300, Cessna 172 | `PlanEngine/AircraftProfile.swift` | 🟡 valores iniciales, falta calibrar con vuelos |
| Nivel de crucero (regla semicircular, techo, distancia) | `PlanEngine/FlightPlanCalculator.swift` | ✅ |
| Perfil vertical con TOC y TOD | idem | ✅ con viento; nivela o baja antes por las restricciones y avisa |
| Combustible (rodaje, viaje, 5 %, alternativo, reserva 30 min) y pesos en kg | idem | ✅ con viento |
| Alternativo: cercano, comercial, pista larga | `PlanEngine/AlternatePicker.swift` | ✅ SAEZ para SABE |
| Pronóstico (TAF) del destino a la hora de llegada y del alternativo una hora después, con categoría VFR/MVFR/IFR/LIFR | `Weather/Taf.swift` | ✅ SACO VFR, SAWH MVFR; aviso si da IFR |
| Altura mínima segura (Grid MORA de `earth_mora.dat`) en el perfil; el nivel sugerido queda por encima, si el avión llega; aviso si no | `NavData/Mora.swift`, `FlightPlanCalculator.terrainWarnings` | ✅ SAME→SCEL 737 a FL260 (MORA 25.200 ft); en Cessna avisa que no llega |
| Nivel sugerido que respeta el "o más" de los procedimientos (FL240 o más en UMKAL) | `FlightPlanCalculator.calculate` | ✅ |
| Aproximación (ILS > LOC > RNAV > VOR > NDB) | `PlanEngine/ProcedureChoice.swift` | ✅ |
| Pista por viento de frente (límite de cruzado por avión) | `PlanEngine/RunwayWind.swift` | ✅ |
| METAR de aviationweather.gov con caché de 10 min | `Weather/Metar.swift` | ✅ |
| Viento en altura (Open-Meteo, niveles de presión) sobre la ruta | `Weather/WindsAloft.swift`, `PlanEngine/WindComponent.swift` | ✅ ~33 kt de frente hacia el oeste |
| Botón "Volar en X-Plane": avión en el puesto, combustible por tanque, carga por estación | `XPlaneBridge/FlightStart.swift` | 🟡 compila; falta probarlo en X-Plane |
| Panel Ruta en la app, perfil vertical, clima, guardar .fms | `App/Sources/Copiloto/Ruta*.swift`, `PerfilView.swift` | ✅ compila y anda en la Mac |

106 pruebas automáticas, todas con datos inventados (nunca datos reales de X-Plane en el repo).

## Probar desde la Terminal

```
cd Packages/CopilotoKit
swift run -c release xpcheck ruta "$HOME/Library/Application Support/Steam/steamapps/common/X-Plane 12" SABE SACO
swift run -c release xpcheck ruta "…/X-Plane 12" SAEZ SAWH --avion A333
swift run -c release xpcheck ruta "…/X-Plane 12" SABE SACO --pista-salida 13 --fms /tmp/SABESACO.fms
swift run -c release xpcheck ruta "…/X-Plane 12" SAME SCEL --avion C172 --nivel 95   # cruza los Andes: avisa la MORA
swift run -c release xpcheck clima SACO SAWH --en-horas 2
```

Imagen del perfil sin permisos de pantalla: `open --env COPILOTO_RUTA="SAME SCEL" --env COPILOTO_FOTO="$PWD/build/fotos/perfil.png" build/Copiloto.app`.

## Resultados con los datos reales (AIRAC 2406 de X-Plane)

- SABE→SACO, 737: `ATOV3B ATOVO UW5 ASISA ASIS1Q`, 368 NM contando la salida y la llegada completas, FL360, 1 h 08 min, 5.130 kg de combustible, alternativo SAOS, llegada pista 01 RNAV.
- SAEZ→SAWH, A330: FL380, 3 h 04 min, 21.910 kg.
- SADF→SAAR, Cessna 172: 8.000 ft, 1 h 23 min, 66 kg.

## Falta para cerrar la fase

- La MORA es por cuadro de 1° y es conservadora (cerca de los Andes da 25.100 ft hasta en Mendoza); las MEA de cada aerovía no vienen en los datos de X-Plane.
- Calibrar consumos con vuelos reales en X-Plane y con SimBrief.
- Probar el .fms en el FMC del 737 y el botón "Volar en X-Plane" (de día, con la Mac en silencio).
