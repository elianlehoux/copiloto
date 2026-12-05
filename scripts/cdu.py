#!/usr/bin/env python3
"""Maneja el FMC (CDU) de X-Plane 12 por la Web API: lee la pantalla y aprieta teclas.
Sirve para probar la guía de cabina sin tocar el simulador.

  python3 scripts/cdu.py                                 → muestra la pantalla
  python3 scripts/cdu.py index ls_1r ls_2l               → INDEX, ROUTE MENU, CO ROUTE LIST
  python3 scripts/cdu.py crz texto:360 ls_1r exec        → CRZ ALT FL360 y EXEC
  python3 scripts/cdu.py legs espera:1 next              → LEGS, esperar 1 s, página siguiente
  python3 scripts/cdu.py borrar                          → CLR apretado largo: vacía el bloc

Las teclas son los comandos sim/FMS/… (index, fpln, legs, dep_arr, clb, crz, des,
exec, next, prev, ls_1l…ls_6r, key_A…, key_clear).
"""
import base64, json, sys, time, urllib.request

API = "http://localhost:8086/api/v3"
KEYS = {" ": "key_space", "/": "key_slash", ".": "key_period", "-": "key_minus"}
_cmds = None
_lines = None


def get(path):
    with urllib.request.urlopen(API + path, timeout=5) as r:
        return json.load(r)


def post(path, body):
    req = urllib.request.Request(API + path, data=json.dumps(body).encode(), method="POST",
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=5) as r:
        return r.read()


def cmd_id(name):
    global _cmds
    if _cmds is None:
        _cmds = {c["name"]: c["id"] for c in get("/commands?limit=5000")["data"]}
    return _cmds["sim/FMS/" + name]


def line_ids():
    global _lines
    if _lines is None:
        prefix = "sim/cockpit2/radios/indicators/fms_cdu1_text_line"
        ids = {int(d["name"][len(prefix):]): d["id"] for d in get("/datarefs?limit=100000")["data"]
               if d["name"].startswith(prefix)}
        _lines = [ids[i] for i in range(16)]
    return _lines


def screen():
    out = []
    for i in line_ids():
        raw = base64.b64decode(get(f"/datarefs/{i}/value")["data"])
        out.append(raw.split(b"\0")[0].decode("utf-8", "replace"))
    return out


def press(name):
    post(f"/command/{cmd_id(name)}/activate", {"duration": 0})
    time.sleep(0.15)


def type_text(text):
    for ch in text.upper():
        press(KEYS.get(ch, "key_" + ch))


if __name__ == "__main__":
    for arg in sys.argv[1:]:
        if arg.startswith("texto:"):
            type_text(arg[6:])
        elif arg.startswith("espera:"):
            time.sleep(float(arg[7:]))
        elif arg == "borrar":
            post(f"/command/{cmd_id('key_clear')}/activate", {"duration": 1.5})
            time.sleep(1.8)
        else:
            press(arg)
    time.sleep(0.4)
    print("+" + "-" * 24 + "+")
    for line in screen():
        print("|" + line.ljust(24)[:24] + "|")
    print("+" + "-" * 24 + "+")
