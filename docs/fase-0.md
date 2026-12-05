# Fase 0: base y pruebas de concepto

Objetivo: comprobar en la Mac de Elian que las cuatro piezas de riesgo funcionan antes de construir encima.

| # | Prueba | Cómo se corre | Resultado |
|---|---|---|---|
| 1 | Leer los datos de navegación de X-Plane (puntos, aerovías, procedimientos, ciclo AIRAC) | `xpcheck datos "<carpeta de X-Plane>"` o la tarjeta 1 de la app | pendiente |
| 2 | Conectarse a X-Plane por la Web API (versión, posición del avión) | `xpcheck xplane` o la tarjeta 2 de la app | pendiente |
| 3 | Hablar con Claude usando el crédito del plan | `cd ai-bridge && npm install && npm run prueba` | pendiente |
| 4 | Mapa con ruta y capas, en claro y oscuro | abrir la app | pendiente |

## Notas

- La Web API escucha en `localhost:8086`. Si en los ajustes de red de X-Plane está "Disable Incoming Traffic", responde 403.
- Sin un vuelo cargado, X-Plane no tiene datarefs y la búsqueda por nombre responde 404: `xpcheck` lo avisa.
- `POST /api/v3/flight` (iniciar un vuelo desde la app) existe desde X-Plane 12.4.
