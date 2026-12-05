#!/usr/bin/env bash
# Abre X-Plane 12 (Steam) para pruebas y espera a que la Web API conteste.
# Steam tiene que estar abierto. Evita el diálogo de opciones de Steam.
# Después de un cierre inesperado X-Plane muestra una vez el aviso de
# "modo seguro" y se queda esperando un clic: si pasa eso, lo cerramos y lo
# abrimos de nuevo (la segunda vez ya no pregunta).
set -euo pipefail

XP="${XP_ROOT:-$HOME/Library/Application Support/Steam/steamapps/common/X-Plane 12}"
PUERTO="${XP_PUERTO:-8086}"

cerrar() {
  pkill -x X-Plane 2>/dev/null || true
  pkill -f "MacOS/X-Plane --report_crash" 2>/dev/null || true
  sleep 3
}

abrir_y_esperar() {
  local segundos=$1; shift
  open --env SteamAppId=2014780 --env SteamGameId=2014780 "$XP/X-Plane.app" --args --no_modal_alerts "$@"
  for i in $(seq 1 $((segundos / 2))); do
    if r=$(curl -s -m 2 "localhost:$PUERTO/api/capabilities") && [ -n "$r" ]; then
      echo "X-Plane listo en $((i * 2)) s: $r"
      return 0
    fi
    sleep 2
  done
  return 1
}

cerrar
if abrir_y_esperar 30 "$@"; then exit 0; fi
echo "Sin respuesta en 30 s (probable aviso de modo seguro). Reabriendo…"
cerrar
if abrir_y_esperar 120 "$@"; then exit 0; fi
echo "X-Plane no contestó" >&2
exit 1
