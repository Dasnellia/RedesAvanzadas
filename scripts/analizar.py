#!/usr/bin/env python3
"""Analiza las capturas de capturas/ con tshark y genera cifras y graficos.

Uso:  python3 scripts/analizar.py
Lee:  capturas/01..06-*.pcap (las genera scripts/capturas.sh)
Deja: capturas/figuras/*.png y capturas/resumen.md
"""
import subprocess
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

CAP = Path(__file__).resolve().parent.parent / "capturas"
FIG = CAP / "figuras"
FIG.mkdir(exist_ok=True)

GRIS, AZUL, ROJO, TINTA, SUAVE = "#9a9890", "#2a6fdb", "#cc3d34", "#1d1d1b", "#6b6a64"
plt.rcParams.update({"font.family": "DejaVu Sans", "font.size": 10, "axes.edgecolor": "#c9c6bc",
                     "axes.labelcolor": TINTA, "xtick.color": SUAVE, "ytick.color": SUAVE,
                     "axes.spines.top": False, "axes.spines.right": False})


def paquetes(nombre):
    """Lista de (tiempo, ip origen, protocolo, info) de una captura."""
    out = subprocess.run(
        ["tshark", "-r", str(CAP / f"{nombre}.pcap"), "-T", "fields", "-E", "separator=|",
         "-e", "frame.time_epoch", "-e", "ip.src", "-e", "ipv6.src", "-e", "_ws.col.Protocol", "-e", "_ws.col.Info"],
        capture_output=True, text=True, check=True).stdout
    filas = []
    for linea in out.splitlines():
        t, ip4, ip6, proto, info = (linea.split("|", 4) + [""] * 5)[:5]
        filas.append((float(t), ip4 or ip6, proto, info))
    return filas


def corte(microondas):
    """El corte es el silencio mas largo sobre la microondas: (inicio, duracion)."""
    ts = [p[0] for p in microondas]
    dur, ini = max((b - a, a) for a, b in zip(ts, ts[1:]))
    return ini, dur


def escenario_corte(mw, sat):
    m, s = paquetes(mw), paquetes(sat)
    t0, _ = corte(m)
    lsu = next(p[0] - t0 for p in s if p[0] > t0 and "LS Update" in p[3])
    mqtt = next(p[0] - t0 for p in s if p[0] > t0 and p[2] == "MQTT")
    return lsu, mqtt, t0


con_lsu, con_mqtt, t_corte = escenario_corte("01-microondas", "02-satelite")
sin_lsu, sin_mqtt, _ = escenario_corte("05-corte-sin-bfd", "06-sin-bfd-satelite")

# ---------- Figura 1: red contra aplicacion ----------
fig, ax = plt.subplots(figsize=(8, 3.0))
filas = [("Sin BFD", sin_lsu, sin_mqtt), ("Con BFD (1 s x 3)", con_lsu, con_mqtt)]
for i, (nom, red, app) in enumerate(filas):
    ax.barh(i + 0.18, red, height=0.32, color=GRIS)
    ax.barh(i - 0.18, app, height=0.32, color=AZUL)
    ax.text(red + 0.8, i + 0.18, f"{red:.1f} s", va="center", color=SUAVE)
    ax.text(app + 0.8, i - 0.18, f"{app:.1f} s", va="center", color=TINTA, fontweight="bold")
ax.set_yticks(range(len(filas)), [f[0] for f in filas])
ax.set_xlabel("Segundos desde el corte de la microondas")
ax.set_xlim(0, max(sin_mqtt, sin_lsu) * 1.15)
ax.legend(["OSPF anuncia el cambio (red)", "Primera lectura por el satélite (aplicación)"],
          loc="upper right", frameon=False, fontsize=9)
ax.set_title(f"La red se recupera en {con_lsu:.0f} s con BFD, pero las lecturas tardan {con_mqtt:.0f} s",
             loc="left", fontsize=11.5, fontweight="bold", color=TINTA)
fig.tight_layout(); fig.savefig(FIG / "01-red-contra-aplicacion.png", dpi=180); plt.close(fig)

# ---------- Figura 2: lecturas que llegan al broker ----------
br = paquetes("03-broker")
pubs = [p[0] - t_corte for p in br if p[2] == "MQTT" and "Publish Message" in p[3] and p[1] == "192.168.10.10"]
huecos = sorted(((b - a, a) for a, b in zip(pubs, pubs[1:])), reverse=True)
fig, ax = plt.subplots(figsize=(8, 2.6))
ax.vlines(pubs, 0, 1, color=AZUL, linewidth=1.4)
ax.axvline(0, color=ROJO, linestyle="--", linewidth=1.2)
ax.text(0.4, 1.08, "corte de la microondas", color=ROJO, fontsize=9)
for dur, ini in huecos[:2]:
    ax.annotate("", xy=(ini, -0.12), xytext=(ini + dur, -0.12),
                arrowprops=dict(arrowstyle="<->", color=TINTA, linewidth=1))
    ax.text(ini + dur / 2, -0.32, f"{dur:.1f} s sin lecturas", ha="center", fontsize=9, color=TINTA)
ax.set_ylim(-0.5, 1.25); ax.set_yticks([])
ax.spines["left"].set_visible(False)
ax.set_xlabel("Segundos desde el corte (cada raya = una lectura publicada en el broker)")
ax.set_title(f"El broker quedó {huecos[0][0]:.1f} s sin lecturas tras el corte y {huecos[1][0]:.1f} s al volver la microondas",
             loc="left", fontsize=11.5, fontweight="bold", color=TINTA)
fig.tight_layout(); fig.savefig(FIG / "02-lecturas-en-el-broker.png", dpi=180); plt.close(fig)

# ---------- Figura 3: VRRP ----------
v = paquetes("04-lan-coe-vrrp")
t0 = v[0][0]
r2 = [p[0] - t0 for p in v if p[2].startswith("VRRP") and p[1] == "192.168.20.2"]
r4 = [p[0] - t0 for p in v if p[2].startswith("VRRP") and p[1] == "192.168.20.3"]
garp = [p[0] - t0 for p in v if p[2] == "ARP" and "Gratuitous ARP for 192.168.20.1" in p[3]]
ult_r2 = max(x for x in r2 if x < r4[0])
fig, ax = plt.subplots(figsize=(8, 2.6))
ax.vlines(r2, 1.6, 2.4, color=GRIS, linewidth=1.6)
ax.vlines(r4, 0.6, 1.4, color=AZUL, linewidth=1.6)
ax.scatter(garp, [3.0] * len(garp), marker="v", color=ROJO, zorder=3)
for g in garp:
    ax.text(g, 3.25, "ARP gratuito", ha="center", fontsize=8, color=ROJO)
ax.annotate("", xy=(ult_r2, 0.2), xytext=(r4[0], 0.2), arrowprops=dict(arrowstyle="<->", color=TINTA))
ax.text((ult_r2 + r4[0]) / 2, -0.25, f"{r4[0] - ult_r2:.1f} s", ha="center", fontsize=9, color=TINTA, fontweight="bold")
ax.set_yticks([1, 2], ["R4 (respaldo)", "R2 (maestro)"])
ax.set_ylim(-0.6, 3.6)
ax.set_xlabel("Segundos de captura en la LAN del COE (cada raya = un anuncio VRRPv3 IPv4)")
ax.set_title(f"R4 toma el gateway {r4[0] - ult_r2:.1f} s después del último anuncio de R2",
             loc="left", fontsize=11.5, fontweight="bold", color=TINTA)
fig.tight_layout(); fig.savefig(FIG / "03-vrrp.png", dpi=180); plt.close(fig)

# ---------- Resumen ----------
(CAP / "resumen.md").write_text(f"""# Resumen de las capturas

| Escenario | OSPF anuncia el cambio por el satélite | Primera lectura MQTT por el satélite |
|---|---|---|
| Corte con BFD (1 s x 3) | {con_lsu:.2f} s | {con_mqtt:.2f} s |
| Corte sin BFD | {sin_lsu:.2f} s | {sin_mqtt:.2f} s |

- Broker sin lecturas tras el corte con BFD: {huecos[0][0]:.1f} s; al volver la microondas: {huecos[1][0]:.1f} s.
- VRRP: último anuncio de R2 a primer anuncio de R4: {r4[0] - ult_r2:.2f} s; ARP gratuitos por 192.168.20.1: {len(garp)}.
- Tiempos medidos desde el último paquete visto en la microondas antes del corte.
""", encoding="utf-8")
print((CAP / "resumen.md").read_text(encoding="utf-8"))
