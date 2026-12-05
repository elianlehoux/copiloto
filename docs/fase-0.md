# Fase 0: base y pruebas de concepto

Objetivo: comprobar en la Mac de Elian que las cuatro piezas de riesgo funcionan antes de construir encima.

| # | Prueba | Cómo se corre | Resultado (5-dic-2026, MacBook Pro M4, macOS 27.2.1, X-Plane 12.4.4 Steam) |
|---|---|---|---|
| 1 | Leer los datos de navegación de X-Plane (puntos, aerovías, procedimientos, ciclo AIRAC) | `xpcheck datos "<carpeta de X-Plane>"` o la tarjeta 1 de la app | ✅ Datos de fábrica, AIRAC 2406. 240.642 puntos en 0,47 s, 109.550 tramos de aerovía (9.812 aerovías) en 0,20 s, 15.911 aeropuertos con CIFP. SABE: 9 SID, 28 STAR, 8 aproximaciones. 0 líneas descartadas. |
| 2 | Conectarse a X-Plane por la Web API (versión, posición del avión) | `xpcheck xplane` o la tarjeta 2 de la app | ✅ API v1, v2 y v3. Lee la posición del avión en vivo. `POST /api/v3/flight` responde `success` y carga el avión pedido. |
| 3 | Hablar con Claude usando el crédito del plan | `cd ai-bridge && npm install && npm run prueba` | ✅ Usa la sesión de Claude Code de la Mac (crédito del plan, no API key). Haiku 5.5 responde en castellano en ~9 s contando el arranque. Costo: US$0,017 la primera llamada, US$0,0002 las siguientes (1.209 tokens de entrada, 71 de salida). |
| 4 | Mapa con ruta y capas, en claro y oscuro | abrir la app | 🟡 La app abre, la interfaz y el cambio claro/oscuro andan. Falta confirmar a ojo que se ven los mosaicos del mapa y la línea de la ruta (la captura en segundo plano no los muestra). |

## Lo que aprendimos de X-Plane en esta Mac

- **Steam tiene que estar abierto.** Si X-Plane se abre solo, se cierra con "Steam must be running".
- **Steam pide elegir la opción de inicio** (X-Plane, Plane Maker, etc.) y espera un clic. Para pruebas automáticas, `scripts/xp-abrir.sh` lo abre directo con `SteamAppId=2014780` y Steam igual valida la licencia.
- **Aviso de modo seguro.** Después de un cierre inesperado, X-Plane pregunta una vez si usar modo seguro y se queda esperando. `xp-abrir.sh` lo detecta y lo reabre.
- **X-Plane hace ruido.** Nunca abrirlo de noche sin silenciar la Mac.
- **Falla de X-Plane 12.4.4 con el 737 y lluvia.** Dos veces, al cargar el 737 en Aeroparque con clima real, X-Plane se cerró a los pocos segundos. El volcado (`scripts/leer-minidump.py`) apunta a `rain_surface::write_force_and_ubo_data` (el efecto de lluvia en el parabrisas). Con clima despejado elegido desde la app, el 737 cargó y no se cerró (prueba corta, hay que repetirla). Idea para la app: al iniciar un vuelo, ofrecer "clima despejado" si el clima real trae lluvia, y avisar el motivo.
- **Arranque con `--no_modal_alerts`:** X-Plane salta el menú y carga solo un vuelo de fábrica (SR22 en LOWS). Una vez volvió a ese vuelo sin que se lo pidiéramos, unos 18 s después de cargar el nuestro. Sin explicar todavía.

## Notas

- La Web API escucha en `localhost:8086`. Si en los ajustes de red de X-Plane está "Disable Incoming Traffic", responde 403.
- Sin un vuelo cargado, X-Plane no tiene datarefs y la búsqueda por nombre responde 404: `xpcheck` lo avisa.
- `POST /api/v3/flight` (iniciar un vuelo desde la app) existe desde X-Plane 12.4. Tarda entre 12 y 21 s en contestar porque espera a que cargue el vuelo.
- Los puestos de estacionamiento de un aeropuerto salen de `apt.dat` (fila 1300). En SABE hay nombres como "39", "57" o "32A".
