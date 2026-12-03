#!/bin/bash
# Experimento 3: falla del router maestro del COE (R2).
# Envia 10 pings por segundo desde el broker (h2) hacia el sensor (h1),
# congela R2 a los 5 s (docker pause: un router colgado, con los cables
# arriba) y cuenta los pings perdidos mientras R4 asume la IP virtual
# 192.168.20.1 / 2001:db8:20::1. Al final descongela R2: no hace falta
# redesplegar.
# Nota: no se usa 'shutdown' en la interfaz de R2 porque en cEOS sobre
# containerlab ese comando tambien deja sin enlace la interfaz de R4.
# Uso: ./failover_vrrp.sh [4|6]

LAB=clab-huaicos
if [ "${1:-4}" = "6" ]; then DST=2001:db8:10::10; FAM=-6; else DST=192.168.10.10; FAM=-4; fi
OUT=$(mktemp)

echo "Ping $FAM a $DST durante 30 s (10 por segundo)..."
docker exec $LAB-h2 ping $FAM -i 0.1 -c 300 -q $DST > "$OUT" &
PID=$!

sleep 5
echo "Congelando R2 (falla del maestro VRRP)..."
docker pause $LAB-r2 > /dev/null

wait $PID
cat "$OUT"
TX=$(grep -oP '\d+(?= packets transmitted)' "$OUT")
RX=$(grep -oP '\d+(?= received)' "$OUT")
echo "Pings perdidos: $((TX - RX))  =>  tiempo de corte aprox.: $(( (TX - RX) * 100 )) ms"
echo
echo "Estado VRRP en R4 (deberia ser Master):"
docker exec $LAB-r4 Cli -p 15 -c "show vrrp brief"

echo
echo "Descongelando R2 (vuelve a ser maestro en unos segundos)..."
docker unpause $LAB-r2 > /dev/null
rm -f "$OUT"
