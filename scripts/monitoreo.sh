#!/bin/bash
# Muestra en vivo, desde la estacion de Defensa Civil (h3), las lecturas que llegan al broker.
# Uso: ./monitoreo.sh [4|6]     (Ctrl+C para salir)

LAB=clab-huaicos
if [ "${1:-4}" = "6" ]; then BROKER=2001:db8:20::10; else BROKER=192.168.20.10; fi
echo "Suscrito a huaicos/# en $BROKER desde h3..."
docker exec -it $LAB-h3 mosquitto_sub -h $BROKER -t 'huaicos/#' -u monitoreo -P Defensa2026 -v
