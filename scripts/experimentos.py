#!/usr/bin/env python3
"""Repite los experimentos del proyecto N veces y guarda cada corrida en un CSV.

Uso:  python3 scripts/experimentos.py [repeticiones] [escenario ...]
      python3 scripts/experimentos.py 10                 # todos, 10 veces (~55 min)
      python3 scripts/experimentos.py 3 corte_bfd vrrp   # solo algunos

Escenarios:
  corte_bfd       la lluvia corta la microondas, BFD 1 s x 3, TCP de fabrica
  corte_bfd_rto1  igual, pero con el reintento de TCP limitado a 1 s (tcp_rto_max_ms)
  corte_sinbfd    la lluvia corta la microondas, sin BFD (dead timer de 40 s)
  vrrp            R2 se cuelga (docker pause) y R4 toma el gateway

En cada corrida se mide:
  red_s    segundos sin respuesta de ping (10 por segundo) alrededor de la falla
  app_s    segundos sin lecturas del sensor alrededor de la falla
  red_vuelta_s / app_vuelta_s   lo mismo cuando la falla se repara
Cada corrida reinicia el sensor, para que el estado de TCP no arrastre de la anterior.
Resultados: resultados/experimentos.csv (se agregan filas). Analisis: scripts/estadistica.py
"""
import csv
import shlex
import re
import subprocess
import sys
import threading
import time
from datetime import datetime
from pathlib import Path

LAB = "clab-huaicos"
BASE = Path(__file__).resolve().parent.parent
SCRIPTS = BASE / "scripts"
S = lambda nombre: shlex.quote(str(SCRIPTS / nombre))  # la ruta tiene espacios
CSV = BASE / "resultados" / "experimentos.csv"
INTERVALO = 0.1  # ping cada 100 ms

ESCENARIOS = {
    # nombre: (bfd, rto_ms, falla, segundos de falla)
    "corte_bfd": ("3", 120000, "corte", 25),
    "corte_bfd_rto1": ("3", 1000, "corte", 25),
    "corte_sinbfd": ("sin", 120000, "corte", 60),
    "vrrp": ("3", 120000, "vrrp", 15),
}
ANTES, DESPUES = 8, 20  # segundos de medicion antes de la falla y despues de repararla


def sh(cmd, **kw):
    return subprocess.run(cmd, shell=True, capture_output=True, text=True, **kw)


def dx(nodo, cmd):
    return sh(f"docker exec {LAB}-{nodo} {cmd}")


def esperar(cond, tope=180, paso=2):
    fin = time.time() + tope
    while time.time() < fin:
        if cond():
            return True
        time.sleep(paso)
    return False


def red_lista():
    """Microondas arriba y en uso, y R2 maestro VRRP."""
    full = "1.1.1.1" in dx("r2", "Cli -p 15 -c 'show ip ospf neighbor'").stdout and \
        "FULL" in dx("r2", "Cli -p 15 -c 'show ip ospf neighbor | include 1.1.1.1'").stdout
    master = "Master" in dx("r2", "Cli -p 15 -c 'show vrrp brief'").stdout
    ping = dx("h1", "ping -c 3 -i 0.2 -W 1 -q 192.168.20.10").stdout
    m = re.search(r"= [\d.]+/([\d.]+)/", ping)
    return full and master and m is not None and float(m.group(1)) < 100  # < 100 ms: no va por el satelite


def preparar(bfd, rto):
    sh(f"{S('lluvia.sh')} despejado")
    sh(f"{S('bfd.sh')} {bfd}")
    for h in ("h1", "h2", "h3"):
        dx(h, f"sh -c 'echo {rto} > /proc/sys/net/ipv4/tcp_rto_max_ms'")
    if not esperar(red_lista, tope=240):
        raise RuntimeError("la red no volvio a su estado normal en 4 minutos")
    dx("h1", "sh -c 'pkill -f sensor.sh; pkill mosquitto_pub'")
    sh(f"docker exec -d {LAB}-h1 sh /sensor.sh 192.168.20.10")
    time.sleep(5)


def capturar(cmd, salida):
    salida.append(sh(cmd).stdout)


def hueco(tiempos, desde, hasta):
    """Hueco mas largo entre marcas consecutivas que empieza dentro de [desde, hasta).
    (La falla tarda unas decimas en aplicarse, por eso se mira la ventana y no un instante.)"""
    marcas = sorted(tiempos)
    huecos = [b - a for a, b in zip(marcas, marcas[1:]) if desde - 1 <= a < hasta]
    return max(huecos) if huecos else float("nan")


def corrida(nombre, rep):
    bfd, rto, falla, dur_falla = ESCENARIOS[nombre]
    preparar(bfd, rto)
    total = ANTES + dur_falla + DESPUES
    origen, destino = ("h2", "192.168.10.10") if falla == "vrrp" else ("h1", "192.168.20.10")
    # en VRRP se mide la lectura que llega a Defensa Civil (pasa por el gateway del COE)
    sub = ("h3", "-h 192.168.20.10 -u monitoreo -P Defensa2026") if falla == "vrrp" else \
          ("h2", "-h localhost -u coe -P Coe2026")
    pings, lecturas = [], []
    hilos = [
        threading.Thread(target=capturar, args=(
            f"docker exec {LAB}-{origen} ping -4 -D -O -i {INTERVALO} -w {total} {destino}", pings)),
        threading.Thread(target=capturar, args=(
            f"docker exec {LAB}-{sub[0]} timeout {total} mosquitto_sub {sub[1]} -t 'huaicos/#' -q 1 "
            f"-i exp-{nombre}-{rep} -F '%U'", lecturas)),
    ]
    for h in hilos:
        h.start()
    time.sleep(ANTES)
    t_falla = time.time()
    if falla == "corte":
        sh(f"{S('lluvia.sh')} corte")
    else:
        sh(f"docker pause {LAB}-r2")
    time.sleep(dur_falla)
    t_repara = time.time()
    if falla == "corte":
        sh(f"{S('lluvia.sh')} despejado")
    else:
        sh(f"docker unpause {LAB}-r2")
    for h in hilos:
        h.join()
    t_fin = t_repara + DESPUES

    resp = [float(m.group(1)) for m in re.finditer(r"\[(\d+\.\d+)\].*time=", pings[0])]
    lect = [float(x) for x in lecturas[0].split() if re.fullmatch(r"\d+\.\d+", x)]
    return {
        "fecha": datetime.now().isoformat(timespec="seconds"), "escenario": nombre, "rep": rep,
        "red_s": round(hueco(resp, t_falla, t_repara), 2), "app_s": round(hueco(lect, t_falla, t_repara), 2),
        "red_vuelta_s": round(hueco(resp, t_repara, t_fin), 2),
        "app_vuelta_s": round(hueco(lect, t_repara, t_fin), 2),
        "lecturas": len(lect),
    }


def main():
    reps = int(sys.argv[1]) if len(sys.argv) > 1 else 10
    escenarios = sys.argv[2:] or list(ESCENARIOS)
    CSV.parent.mkdir(exist_ok=True)
    nuevo = not CSV.exists()
    with CSV.open("a", newline="") as f:
        w = csv.DictWriter(f, fieldnames=["fecha", "escenario", "rep", "red_s", "app_s",
                                          "red_vuelta_s", "app_vuelta_s", "lecturas"])
        if nuevo:
            w.writeheader()
        try:
            for nombre in escenarios:
                for rep in range(1, reps + 1):
                    fila = corrida(nombre, rep)
                    w.writerow(fila)
                    f.flush()
                    print(f"[{fila['fecha']}] {nombre} {rep}/{reps}: red {fila['red_s']} s, "
                          f"lecturas {fila['app_s']} s | al reparar: red {fila['red_vuelta_s']} s, "
                          f"lecturas {fila['app_vuelta_s']} s", flush=True)
        finally:
            preparar_final()


def preparar_final():
    sh(f"docker unpause {LAB}-r2")
    sh(f"{S('lluvia.sh')} despejado")
    sh(f"{S('bfd.sh')} 3")
    for h in ("h1", "h2", "h3"):
        dx(h, "sh -c 'echo 120000 > /proc/sys/net/ipv4/tcp_rto_max_ms'")


if __name__ == "__main__":
    main()
