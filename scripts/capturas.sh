#!/bin/bash
# Captura con tcpdump los escenarios del proyecto, listos para Wireshark.
# Guarda los .pcap en capturas/ (junto a la topologia).
# Uso: ./capturas.sh [microondas|vrrp|sinbfd|capa3|todo]
#
#   microondas -> corte de la microondas con BFD y vuelta del enlace
#                 01-microondas.pcap  (R1 e1-1: OSPFv2, OSPFv3, BFD, MQTT)
#                 02-satelite.pcap    (R3 e1-1: el trafico desviado, +600 ms)
#                 03-broker.pcap      (h2 eth1: MQTT del sensor y del monitoreo)
#   vrrp       -> R2 se congela y R4 toma el gateway
#                 04-lan-coe-vrrp.pcap (h2 eth1: VRRPv3 IPv4 e IPv6, ARP, ND)
#   sinbfd     -> corte de la microondas sin BFD (OSPF espera su dead timer)
#                 05-corte-sin-bfd.pcap   (R1 e1-1)
#                 06-sin-bfd-satelite.pcap (R3 e1-1: cuando llega el trafico desviado)
#   capa3      -> SW3 (SONiC, switch de capa 3): OSPF con R3, ruteo entre VLAN y ACL
#                 07-sw3-ospf.pcap             (R3 e1-3: OSPFv2 con MD5 y OSPFv3 rearmandose)
#                 08-sw3-vlan31-operadores.pcap (SW3 Ethernet8: lo que manda h4)
#                 09-sw3-vlan30-monitoreo.pcap  (SW3 Ethernet4: lo que llega a h3 tras enrutar)

LAB=clab-huaicos
DIR=$(cd "$(dirname "$0")" && pwd)
OUT="$DIR/../capturas"
mkdir -p "$OUT"

cap() {  # cap <nodo> <interfaz> <archivo>  -> deja el PID en CAPS
  sudo ip netns exec $LAB-$1 tcpdump -i "$2" -U -s 0 -w "$OUT/$3" > /dev/null 2>&1 &
  CAPS="$CAPS $!"
}
parar() { sleep 1; sudo kill $CAPS 2> /dev/null; wait $CAPS 2> /dev/null; CAPS=""; }
paso() { echo "[$(date +%T)] $*"; }

# Tras varios cortes la sesion MQTT del sensor puede quedar colgada (0 lecturas): se reinicia antes de cada escenario.
reiniciar_sensor() {
  docker exec $LAB-h1 pkill -f sensor.sh; docker exec $LAB-h1 pkill mosquitto_pub; sleep 1
  docker exec -d $LAB-h1 sh /sensor.sh 192.168.20.10; sleep 5
}

microondas() {
  "$DIR/bfd.sh" 3 > /dev/null; "$DIR/lluvia.sh" despejado > /dev/null; sleep 5; reiniciar_sensor
  paso "Capturando: microondas, satelite y broker"
  cap r1 e1-1 01-microondas.pcap; cap r3 e1-1 02-satelite.pcap; cap h2 eth1 03-broker.pcap
  sleep 15; paso "Corte de la microondas (100 % de perdida)"; "$DIR/lluvia.sh" corte > /dev/null
  sleep 25; paso "Despeja: la microondas vuelve"; "$DIR/lluvia.sh" despejado > /dev/null
  sleep 30; parar; paso "Listo: 01, 02 y 03"
}

vrrp() {
  paso "Capturando: LAN del COE"
  cap h2 eth1 04-lan-coe-vrrp.pcap
  sleep 8; paso "Congelando R2 (maestro VRRP)"; docker pause $LAB-r2 > /dev/null
  sleep 15; paso "Descongelando R2"; docker unpause $LAB-r2 > /dev/null
  sleep 15; parar; paso "Listo: 04"
}

sinbfd() {
  reiniciar_sensor
  "$DIR/bfd.sh" sin > /dev/null; "$DIR/lluvia.sh" despejado > /dev/null; sleep 5
  paso "Capturando: microondas sin BFD"
  cap r1 e1-1 05-corte-sin-bfd.pcap; cap r3 e1-1 06-sin-bfd-satelite.pcap
  sleep 12; paso "Corte de la microondas (100 % de perdida)"; "$DIR/lluvia.sh" corte > /dev/null
  sleep 50; paso "Despeja"; "$DIR/lluvia.sh" despejado > /dev/null
  sleep 15; parar; "$DIR/bfd.sh" 3 > /dev/null; paso "Listo: 05 y 06"
}

capa3() {
  local ospf="network-instance default protocols ospf instance"
  paso "Capturando: enlace R3-SW3 y las dos VLAN de SW3"
  cap r3 e1-3 07-sw3-ospf.pcap; cap sw3 eth3 08-sw3-vlan31-operadores.pcap; cap sw3 eth2 09-sw3-vlan30-monitoreo.pcap
  sleep 3; paso "R3 apaga y prende OSPF hacia SW3 (la adyacencia se rearma)"
  for v in v4 v6; do docker exec $LAB-r3 sr_cli -ec "set / $ospf $v area 0.0.0.30 interface ethernet-1/3.0 admin-state disable" > /dev/null; done
  sleep 3
  for v in v4 v6; do docker exec $LAB-r3 sr_cli -ec "set / $ospf $v area 0.0.0.30 interface ethernet-1/3.0 admin-state enable" > /dev/null; done
  until docker exec $LAB-sw3 vtysh -c "show ip ospf neighbor" | grep -q Full; do sleep 1; done
  sleep 8; paso "h4 (VLAN 31) hace ping a h3 (VLAN 30): SW3 enruta entre VLAN"
  docker exec $LAB-h4 ping -c 3 192.168.30.10 > /dev/null
  paso "h4 lee las lecturas del broker por MQTT (la ACL lo permite)"
  docker exec $LAB-h4 timeout 6 mosquitto_sub -h 192.168.20.10 -u operador -P Operador2026 -t 'huaicos/#' -C 3 > /dev/null
  paso "h4 intenta SSH a R3 y MQTT a h3 (la ACL los bota)"
  docker exec $LAB-h4 nc -w 4 10.0.33.1 22 < /dev/null > /dev/null 2>&1
  docker exec $LAB-h4 nc -w 4 192.168.30.10 1883 < /dev/null > /dev/null 2>&1
  sleep 2; parar; paso "Listo: 07, 08 y 09"
}

case "${1:-todo}" in
  microondas) microondas ;;
  vrrp) vrrp ;;
  sinbfd) sinbfd ;;
  capa3) capa3 ;;
  todo) microondas; sleep 10; vrrp; sleep 10; sinbfd; sleep 10; capa3 ;;
  *) echo "Uso: $0 [microondas|vrrp|sinbfd|capa3|todo]"; exit 1 ;;
esac
sudo chown "$(id -u):$(id -g)" "$OUT"/*.pcap
ls -la "$OUT"
