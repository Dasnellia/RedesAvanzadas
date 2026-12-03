#!/bin/bash
# Verificacion rapida del laboratorio: OSPF, BFD, VRRP y conectividad IPv4/IPv6.
# Uso: ./verificar.sh

LAB=clab-huaicos
nokia() { docker exec $LAB-$1 sr_cli "$2"; }
arista() { docker exec $LAB-$1 Cli -p 15 -c "$2"; }

for r in r1 r3; do
  echo "================ ${r^^} (Nokia): vecinos OSPFv2 y OSPFv3 ================"
  nokia $r "show network-instance default protocols ospf neighbor" | grep -E "Instance|ethernet"
done
for r in r2 r4; do
  echo "================ ${r^^} (Arista): vecinos OSPFv2 y OSPFv3 ================"
  arista $r "show ip ospf neighbor" | tail -n +2
  arista $r "show ipv6 ospf neighbor" | grep -E "^[0-9]"
done

echo "================ BFD en la microondas (R2) ================"
arista r2 "show bfd peers" | tail -n +3

echo "================ VRRP en el COE ================"
arista r2 "show vrrp brief" | tail -n +3
arista r4 "show vrrp brief" | tail -n +3

echo "================ Conectividad ================"
p() { printf "%-38s" "$1"; docker exec $LAB-$2 ping $3 -c 3 -W 2 -q $4 > /dev/null 2>&1 && echo "OK" || echo "FALLA"; }
p "h1 -> h2 IPv4 (sensor a broker)"     h1 -4 192.168.20.10
p "h1 -> h2 IPv6 (sensor a broker)"     h1 -6 2001:db8:20::10
p "h3 -> h2 IPv4 (monitoreo a broker)"  h3 -4 192.168.20.10
p "h3 -> h2 IPv6 (monitoreo a broker)"  h3 -6 2001:db8:20::10
p "h3 -> h1 IPv4 (monitoreo a sensor)"  h3 -4 192.168.10.10
p "h3 -> h1 IPv6 (monitoreo a sensor)"  h3 -6 2001:db8:10::10

p "h4 -> h2 IPv4 (operador a broker)"   h4 -4 192.168.20.10
p "h4 -> h2 IPv6 (operador a broker)"   h4 -6 2001:db8:20::10
p "h4 -> h3 IPv4 (entre VLAN, en SW3)"  h4 -4 192.168.30.10

echo "================ SW3 capa 3 (SONiC): vecinos OSPF y SVIs ================"
docker exec $LAB-sw3 vtysh -c "show ip ospf neighbor" -c "show ipv6 ospf6 neighbor" | grep -E "Full"
docker exec $LAB-sw3 show vlan brief 2>/dev/null | grep -E "^\|\s+3[01]"
printf "%-38s" "ACL: h4 -> SSH de R3 (debe fallar)"
docker exec $LAB-h4 nc -w 3 10.0.33.1 22 </dev/null >/dev/null 2>&1 && echo "FALLA (paso)" || echo "OK (bloqueado)"
printf "%-38s" "ACL: h4 -> MQTT del broker (pasa)"
docker exec $LAB-h4 timeout 5 mosquitto_sub -h 192.168.20.10 -u operador -P Operador2026 -t 'huaicos/#' -C 1 >/dev/null 2>&1 && echo "OK" || echo "FALLA (el sensor esta corriendo?)"

echo "================ OSPF multiarea: area 0 (WAN y COE), 10 (Quebrada), 30 stub (Defensa Civil) ================"
printf "%-38s" "R2 ve la quebrada entre areas (O IA)"
docker exec $LAB-r2 Cli -p 15 -c "show ip route ospf" | grep -qE "O IA +192.168.10.0/24" && echo OK || echo FALLA
printf "%-38s" "R3 (ABR) resume DC en 192.168.30.0/23"
docker exec $LAB-r2 Cli -p 15 -c "show ip route ospf" | grep -qE "O IA +192.168.30.0/23" && echo OK || echo FALLA
printf "%-38s" "Area 30 stub: SW3 sin LSA externas"
[ "$(docker exec $LAB-sw3 vtysh -c 'show ip ospf database external' | grep -c 'Link State ID')" = 0 ] && echo OK || echo FALLA

echo "================ Ruta del sensor al broker ================"
docker exec $LAB-h1 traceroute -n -m 6 -w 1 192.168.20.10 | tail -n +2
