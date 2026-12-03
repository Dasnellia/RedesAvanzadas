#!/bin/bash
# Cambia BFD en la microondas (R1 Nokia y R2 Arista) a la vez.
# Uso: ./bfd.sh 3|5|sin
#   3   -> 1 s x 3 (detecta un corte en 3 s)
#   5   -> 1 s x 5 (detecta un corte en 5 s)
# El intervalo es de 1 s porque SR Linux en contenedor no acepta menos
# ("Minimum value is 1000000 on this platform"); en hardware baja a ms.
#   sin -> OSPF sin BFD (solo el dead timer de 40 s)

LAB=clab-huaicos
case "$1" in
  3|5)
    docker exec $LAB-r1 sr_cli -ec "set / bfd subinterface ethernet-1/1.0 detection-multiplier $1" > /dev/null
    docker exec $LAB-r1 sr_cli -ec "set / network-instance default protocols ospf instance v4 area 0.0.0.0 interface ethernet-1/1.0 failure-detection enable-bfd true" > /dev/null
    docker exec $LAB-r1 sr_cli -ec "set / network-instance default protocols ospf instance v6 area 0.0.0.0 interface ethernet-1/1.0 failure-detection enable-bfd true" > /dev/null
    docker exec $LAB-r2 Cli -p 15 -c $'configure\ninterface Ethernet1\nbfd interval 1000 min-rx 1000 multiplier '"$1"$'\nip ospf neighbor bfd\nipv6 ospf bfd\nend' > /dev/null
    echo "BFD activo en la microondas: 1 s x $1 (detecta un corte en $1 s)" ;;
  sin)
    docker exec $LAB-r1 sr_cli -ec "set / network-instance default protocols ospf instance v4 area 0.0.0.0 interface ethernet-1/1.0 failure-detection enable-bfd false" > /dev/null
    docker exec $LAB-r1 sr_cli -ec "set / network-instance default protocols ospf instance v6 area 0.0.0.0 interface ethernet-1/1.0 failure-detection enable-bfd false" > /dev/null
    docker exec $LAB-r2 Cli -p 15 -c $'configure\ninterface Ethernet1\nno ip ospf neighbor bfd\nno ipv6 ospf bfd\nend' > /dev/null
    echo "BFD apagado en OSPF: la microondas depende del dead timer (40 s)" ;;
  *) echo "Uso: $0 3|5|sin"; exit 1 ;;
esac
