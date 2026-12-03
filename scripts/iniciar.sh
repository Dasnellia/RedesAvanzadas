#!/bin/bash
# Ejecutar despues de: containerlab deploy -t huaicos.clab.yml
# 1) Aplica la latencia del satelite (300 ms por sentido) en el enlace R1-R3
# 2) Arranca el sensor de la quebrada en segundo plano
# Uso: ./iniciar.sh [4|6]   (por defecto el sensor publica por IPv4)

LAB=clab-huaicos
VER=${1:-4}

echo "[1/2] Latencia satelital de 300 ms en R1 e1-2 y R3 e1-1..."
containerlab tools netem set -n $LAB-r1 -i e1-2 --delay 300ms
containerlab tools netem set -n $LAB-r3 -i e1-1 --delay 300ms

if [ "$VER" = "6" ]; then BROKER=2001:db8:20::10; else BROKER=192.168.20.10; fi
echo "[2/2] Arrancando el sensor (broker $BROKER)..."
docker exec -d $LAB-h1 sh /sensor.sh $BROKER

echo "Listo. Revise el estado con ./scripts/verificar.sh"
