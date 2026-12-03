#!/bin/bash
# Simula una crecida del rio: el sensor manda lluvia fuerte y nivel por
# encima de 200 cm, y Zabbix dispara "Nivel del rio alto en la quebrada".
# Uso: ./crecida.sh on|off
LAB=clab-huaicos
case "$1" in
  on)  docker exec $LAB-h1 touch /tmp/crecida; echo "Crecida activada: nivel del rio por encima de 200 cm" ;;
  off) docker exec $LAB-h1 rm -f /tmp/crecida; echo "Crecida desactivada" ;;
  *) echo "Uso: $0 on|off"; exit 1 ;;
esac
