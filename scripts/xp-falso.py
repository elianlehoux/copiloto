#!/usr/bin/env python3
"""X-Plane falso para probar Copiloto sin abrir el simulador (no hace ruido).

Contesta como la Web API de X-Plane en localhost:8086: capacidades, datarefs de posición
y POST /api/v3/flight. El avión vuela en línea recta entre dos puntos, subiendo.

Uso: python3 scripts/xp-falso.py [lat1 lon1 lat2 lon2]
Por defecto vuela de ATOVO a ASISA (ruta SABE–SACO) a 420 kt.
"""
import json
import math
import sys
import time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

A = (-34.061111, -59.150556)  # ATOVO
B = (-31.667222, -63.214444)  # ASISA
if len(sys.argv) == 5:
    A = (float(sys.argv[1]), float(sys.argv[2]))
    B = (float(sys.argv[3]), float(sys.argv[4]))

GS_KT = 420.0
START = time.time()
NAMES = {
    "sim/flightmodel/position/latitude": 1,
    "sim/flightmodel/position/longitude": 2,
    "sim/flightmodel/position/elevation": 3,
    "sim/flightmodel/position/psi": 4,
    "sim/flightmodel/position/groundspeed": 5,
}


def distance_nm(a, b):
    la1, lo1, la2, lo2 = map(math.radians, (a[0], a[1], b[0], b[1]))
    h = math.sin((la2 - la1) / 2) ** 2 + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    return 2 * 3440.065 * math.asin(math.sqrt(h))


def state():
    total = distance_nm(A, B)
    flown = (time.time() - START) * GS_KT / 3600 * 20  # 20 veces más rápido
    t = min(1.0, flown / total) if total else 1.0
    lat = A[0] + (B[0] - A[0]) * t
    lon = A[1] + (B[1] - A[1]) * t
    heading = math.degrees(math.atan2((B[1] - A[1]) * math.cos(math.radians(lat)), B[0] - A[0])) % 360
    alt_ft = min(36000, 12000 + flown * 300)
    return {1: lat, 2: lon, 3: alt_ft / 3.28084, 4: heading, 5: GS_KT / 1.943844}


class Handler(BaseHTTPRequestHandler):
    def _json(self, status, body):
        data = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        url = urlparse(self.path)
        if url.path == "/api/capabilities":
            return self._json(200, {"api": {"versions": ["v1", "v2", "v3"]}, "x-plane": {"version": "12.4.4 (falso)"}})
        parts = url.path.strip("/").split("/")
        if len(parts) == 3 and parts[2] == "datarefs":
            names = parse_qs(url.query).get("filter[name]", [])
            return self._json(200, {"data": [{"id": NAMES[n], "name": n} for n in names if n in NAMES]})
        if len(parts) == 5 and parts[2] == "datarefs" and parts[4] == "value":
            return self._json(200, {"data": state().get(int(parts[3]), 0)})
        self._json(404, {"error_code": "not_found"})

    def do_POST(self):
        length = int(self.headers.get("Content-Length", 0))
        body = self.rfile.read(length)
        if urlparse(self.path).path == "/api/v3/flight":
            print("POST /api/v3/flight", body.decode()[:400], flush=True)
            return self._json(200, {})
        self._json(404, {"error_code": "not_found"})

    def log_message(self, *args):
        pass


if __name__ == "__main__":
    print(f"X-Plane falso en http://localhost:8086 ({A} → {B})", flush=True)
    ThreadingHTTPServer(("127.0.0.1", 8086), Handler).serve_forever()
