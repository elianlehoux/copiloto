#!/usr/bin/env python3
"""Baja la lista oficial de aeródromos y helipuertos de la ANAC (datos.transporte.gob.ar)
y genera Packages/CopilotoKit/Sources/NavData/ANACAerodromosDatos.swift.

    python3 scripts/actualizar-anac.py            # baja la lista
    python3 scripts/actualizar-anac.py lista.csv  # usa un CSV ya bajado
"""
import csv, io, os, sys, urllib.request

URL = ("https://datos.transporte.gob.ar/dataset/62b3fe5f-ffe6-4d8f-9d59-bfabe75d1ee8/"
       "resource/eb54e49e-9a5a-4614-91f4-526c650d0105/download/aeropuertos_detalle.csv")
RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DESTINO = os.path.join(RAIZ, "Packages/CopilotoKit/Sources/NavData/ANACAerodromosDatos.swift")

if len(sys.argv) > 1:
    texto = open(sys.argv[1], encoding="utf-8-sig").read()
else:
    req = urllib.request.Request(URL, headers={"User-Agent": "Mozilla/5.0"})
    texto = urllib.request.urlopen(req, timeout=60).read().decode("utf-8-sig")

filas = []
for r in csv.DictReader(io.StringIO(texto), delimiter=";"):
    if r.get("inhab", "").strip().upper() == "SI":
        continue
    # En el CSV de la ANAC las columnas «latitud» y «longitud» vienen invertidas.
    a, b = float(r["latitud"]), float(r["longitud"])
    lat, lon = (b, a) if a < -50 else (a, b)
    tipo = "H" if r["tipo"].startswith("Heli") else "A"
    nombre = r["denominacion"].replace(";", ",").replace('"', "").strip()
    filas.append(f'{r["local"].strip()};{r["oaci"].strip()};{tipo};{nombre};{lat:.5f};{lon:.5f}')

with open(DESTINO, "w", encoding="utf-8") as f:
    f.write("// Generado por scripts/actualizar-anac.py a partir de la lista de aeródromos de la ANAC\n")
    f.write("// (datos.transporte.gob.ar, «Detalle de aeródromos y helipuertos»). No editar a mano.\n\n")
    f.write("extension ANACAerodromos {\n")
    f.write("    /// local;oaci;tipo (A aeródromo, H helipuerto);denominación;lat;lon\n")
    f.write('    static let datos = """\n')
    f.write("\n".join(filas))
    f.write('\n"""\n}\n')
print(f"{len(filas)} aeródromos → {DESTINO}")
