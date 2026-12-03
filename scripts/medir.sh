#!/bin/bash
# Escucha en el broker (h2) las lecturas del sensor durante N segundos,
# guarda un CSV con la latencia de cada lectura e imprime un resumen.
# Uso: ./medir.sh <segundos> <archivo.csv>
# Ejemplo: ./medir.sh 60 resultados/moderada.csv

export LC_ALL=C   # punto decimal en awk aunque el sistema este en espanol
LAB=clab-huaicos
DUR=${1:-60}
OUT=${2:-resultado.csv}
mkdir -p "$(dirname "$OUT")"

echo "Midiendo durante $DUR s..."
echo "seq,enviado,recibido,latencia_ms" > "$OUT"

# %U = hora de recepcion (Unix con nanosegundos), %p = contenido del mensaje
docker exec $LAB-h2 timeout "$DUR" \
  mosquitto_sub -h localhost -t 'huaicos/#' -q 1 -u coe -P Coe2026 -F '%U %p' \
| awk '{
    recv = $1; p = $2
    match(p, /"seq":[0-9]+/);  seq = substr(p, RSTART + 6, RLENGTH - 6)
    match(p, /"ts":[0-9.]+/);  ts  = substr(p, RSTART + 5, RLENGTH - 5)
    printf "%s,%s,%s,%.1f\n", seq, ts, recv, (recv - ts) * 1000
  }' >> "$OUT"

awk -F, -v dur="$DUR" 'NR > 1 { n++; s += $4; if ($4 > max) max = $4 }
  END {
    printf "Lecturas recibidas: %d de ~%d esperadas (%.1f%%)\n", n, dur, (n / dur) * 100
    if (n > 0) printf "Latencia promedio: %.1f ms | maxima: %.1f ms\n", s / n, max
  }' "$OUT"
echo "Datos guardados en $OUT"
