#!/bin/sh
# Simula un pluviometro y un sensor de nivel del rio en la quebrada.
# Publica una lectura por segundo en el broker MQTT del COE por UNA sola
# conexion abierta (como un sensor real), no una conexion por lectura.
# Uso dentro de h1:  sh /sensor.sh [broker]
#   broker por defecto: 192.168.20.10 (IPv4). Para IPv6: 2001:db8:20::10

BROKER=${1:-192.168.20.10}
TOPICO=huaicos/quebrada1

while true; do
  seq=0
  while true; do
    seq=$((seq + 1))
    if [ -f /tmp/crecida ]; then       # modo crecida: ./scripts/crecida.sh on
      lluvia=$((40 + RANDOM % 40))     # mm/h
      nivel=$((210 + RANDOM % 40))     # cm: por encima del umbral de alerta (200)
    else
      lluvia=$((RANDOM % 40))          # mm/h simulados
      nivel=$((120 + RANDOM % 60))     # cm simulados
    fi
    ts=$(date +%s.%N)
    echo "{\"estacion\":\"quebrada1\",\"seq\":$seq,\"lluvia_mm\":$lluvia,\"nivel_rio_cm\":$nivel,\"ts\":$ts}"
    sleep 1
  done | mosquitto_pub -h "$BROKER" -t "$TOPICO" -q 1 -l -i sensor-quebrada1 -u sensor -P Quebrada2026
  sleep 1   # si se corta la conexion, vuelve a conectarse
done
