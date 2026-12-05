#!/usr/bin/env python3
"""Lee un minidump de X-Plane (crashpad, arm64) y muestra dónde se cerró.

Uso: python3 scripts/leer-minidump.py <archivo.dmp> [ruta del binario X-Plane]
Imprime la dirección del fallo, PC y LR, y las direcciones de retorno que
encuentra en la pila del hilo que falló, simbolizadas con atos.
"""
import struct
import subprocess
import sys


def main() -> None:
    path = sys.argv[1]
    binary = sys.argv[2] if len(sys.argv) > 2 else None
    d = open(path, "rb").read()
    _sig, _ver, n, rva = struct.unpack_from("<IIII", d, 0)
    streams = {}
    for i in range(n):
        t, size, off = struct.unpack_from("<III", d, rva + i * 12)
        streams[t] = (size, off)

    # Módulos (tipo 4)
    mods = []
    size, off = streams[4]
    cnt = struct.unpack_from("<I", d, off)[0]
    for j in range(cnt):
        e = off + 4 + j * 108
        base, sz = struct.unpack_from("<QI", d, e)
        nrva = struct.unpack_from("<I", d, e + 20)[0]
        ln = struct.unpack_from("<I", d, nrva)[0]
        name = d[nrva + 4:nrva + 4 + ln].decode("utf-16le", "ignore")
        mods.append((base, sz, name))

    def where(a):
        for b, s, nm in mods:
            if b <= a < b + s:
                return nm, b
        return None, None

    # Excepción (tipo 6)
    size, off = streams[6]
    tid = struct.unpack_from("<I", d, off)[0]
    code, _flags, _rec, addr = struct.unpack_from("<IIQQ", d, off + 8)
    ctx_size, ctx_rva = struct.unpack_from("<II", d, off + 8 + 152)
    regs = struct.unpack_from("<29Q", d, ctx_rva + 8)
    fp, lr, sp, pc = struct.unpack_from("<4Q", d, ctx_rva + 8 + 29 * 8)
    print(f"hilo {tid} código {code:#x} dirección del fallo {addr:#x}")

    xp_base = None
    for b, s, nm in mods:
        if nm.endswith("/MacOS/X-Plane"):
            xp_base = b

    addrs = [("PC", pc), ("LR", lr)]

    # Pila del hilo (tipo 3) para buscar direcciones de retorno.
    size, off = streams[3]
    tcnt = struct.unpack_from("<I", d, off)[0]
    for j in range(tcnt):
        e = off + 4 + j * 48
        t_id = struct.unpack_from("<I", d, e)[0]
        if t_id != tid:
            continue
        st_start, st_size, st_rva = struct.unpack_from("<QII", d, e + 24)
        found = 0
        for k in range(0, st_size, 8):
            v = struct.unpack_from("<Q", d, st_rva + k)[0]
            nm, b = where(v)
            if nm and nm.endswith("/MacOS/X-Plane"):
                addrs.append((f"pila+{k:#x}", v))
                found += 1
                if found >= 25:
                    break

    for label, a in addrs:
        nm, b = where(a)
        short = nm.split("/")[-1] if nm else "?"
        sym = ""
        if binary and nm and nm.endswith("/MacOS/X-Plane"):
            try:
                sym = subprocess.run(
                    ["atos", "-o", binary, "-l", hex(b), hex(a)],
                    capture_output=True, text=True, timeout=30,
                ).stdout.strip()
            except Exception as exc:  # noqa: BLE001
                sym = f"(atos falló: {exc})"
        elif nm:
            sym = f"{short}+{a - b:#x}"
        print(f"{label:>12} {a:#x} {sym}")


if __name__ == "__main__":
    main()
