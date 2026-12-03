#!/bin/bash
# Experimento 2: corte total de la microondas por lluvia.
# Envia 10 pings por segundo desde el sensor (h1) al broker (h2), corta la
# microondas a los 5 s y cuenta los pings perdidos.
# Tiempo de corte aproximado = pings perdidos x 100 ms.
# Uso: ./failover_microondas.sh [4|6]

LAB=clab-huaicos
DIR=$(cd "$(dirname "$0")" && pwd)
if [ "${1:-4}" = "6" ]; then DST=2001:db8:20::10; FAM=-6; else DST=192.168.20.10; FAM=-4; fi

"$DIR/lluvia.sh" despejado > /dev/null
sleep 2

echo "Ping $FAM a $DST durante 60 s (10 por segundo)..."
docker exec $LAB-h1 ping $FAM -i 0.1 -c 600 -q $DST > /tmp/failover_mw.txt &
PID=$!

sleep 5
echo "Cortando la microondas (100 % de perdida)..."
"$DIR/lluvia.sh" corte > /dev/null

wait $PID
"$DIR/lluvia.sh" despejado > /dev/null

cat /tmp/failover_mw.txt
TX=$(grep -oP '\d+(?= packets transmitted)' /tmp/failover_mw.txt)
RX=$(grep -oP '\d+(?= received)' /tmp/failover_mw.txt)
echo "Pings perdidos: $((TX - RX))  =>  tiempo de corte aprox.: $(( (TX - RX) * 100 )) ms"
