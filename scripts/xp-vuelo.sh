#!/usr/bin/env bash
# Inicia un vuelo en X-Plane por la Web API (v3) y espera a ver si sigue vivo.
# Uso: scripts/xp-vuelo.sh '<json del vuelo>' [segundos de espera]
set -euo pipefail

XP="${XP_ROOT:-$HOME/Library/Application Support/Steam/steamapps/common/X-Plane 12}"
PUERTO="${XP_PUERTO:-8086}"
CUERPO="{\"data\":$1}"
ESPERA="${2:-45}"

curl -s -m 60 -w "\nHTTP %{http_code} en %{time_total}s\n" \
  -X POST "localhost:$PUERTO/api/v3/flight" \
  -H 'Content-Type: application/json' -d "$CUERPO"

sleep "$ESPERA"
if pgrep -qx X-Plane && curl -s -m 3 "localhost:$PUERTO/api/capabilities" >/dev/null; then
  if grep -q "This application has crashed" "$XP/Log.txt"; then
    echo "RESULTADO: X-Plane se cerró (reiniciado por el gestor de fallos)"
  else
    echo "RESULTADO: X-Plane sigue vivo"
  fi
else
  echo "RESULTADO: X-Plane se cerró"
fi
