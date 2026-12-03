#!/bin/bash
# SW3: switch de capa 3 de Defensa Civil con SONiC (docker-sonic-vs).
# containerlab lo lanza en segundo plano al crear el nodo: espera a que SONiC
# termine de arrancar y aplica la configuracion. Registro: /var/log/arranque-sw3.log
#
# Puertos: eth1 = Ethernet0 (puerto ruteado a R3), eth2 = Ethernet4 (h3, VLAN 30),
#          eth3 = Ethernet8 (h4, VLAN 31)
set -x

# La CLI de SONiC llama a sudo y la imagen no lo trae (ya somos root)
printf '#!/bin/sh\nexec "$@"\n' > /usr/local/bin/sudo; chmod +x /usr/local/bin/sudo

listo() { supervisorctl status "$1" 2>/dev/null | grep -q RUNNING; }
until listo vlanmgrd && listo intfmgrd && listo zebra && listo orchagent; do sleep 2; done
sleep 5

# --- Capa 2: VLAN de acceso ---
for p in Ethernet0 Ethernet4 Ethernet8; do config interface mtu $p 1500; config interface startup $p; done
config vlan add 30
config vlan add 31
config vlan member add -u 30 Ethernet4
config vlan member add -u 31 Ethernet8

# --- Capa 3: SVIs (gateways de cada VLAN) y puerto ruteado hacia R3 ---
config interface ip add Vlan30 192.168.30.1/24
config interface ip add Vlan30 2001:db8:30::1/64
config interface ip add Vlan31 192.168.31.1/24
config interface ip add Vlan31 2001:db8:31::1/64
config interface ip add Ethernet0 10.0.33.2/30
config interface ip add Ethernet0 2001:db8:33::2/64

# El switch virtual deja abajo los enlaces de containerlab tras reconfigurar los puertos
sleep 3
for i in 1 2 3; do ip link set eth$i up; done

# El switch virtual reenvia por el kernel: IPv6 viene con el reenvio apagado
sysctl -w net.ipv6.conf.all.forwarding=1

# --- OSPF: SONiC trae FRR, pero sin ospfd/ospf6d encendidos ---
/usr/lib/frr/ospfd -d -A 127.0.0.1 -u frr -g frr --limit-fds 100000
/usr/lib/frr/ospf6d -d -A ::1 -u frr -g frr --limit-fds 100000
sleep 2
vtysh -f /etc/sonic/sw3-ospf.conf

# --- ACL de operadores (VLAN 31): solo MQTT al broker y ping ---
# La ACL propia de SONiC (ACL_TABLE) no se aplica en el switch virtual: el trafico
# lo enruta el kernel Linux del switch, asi que el filtro va en iptables/ip6tables.
iptables -N OPERADORES
iptables -A OPERADORES -p tcp -s 192.168.31.0/24 -d 192.168.20.0/24 --dport 1883 -j ACCEPT
iptables -A OPERADORES -p icmp -s 192.168.31.0/24 -j ACCEPT
iptables -A OPERADORES -j LOG --log-prefix "ACL-OPERADORES "
iptables -A OPERADORES -j DROP
iptables -I FORWARD -i Vlan31 -j OPERADORES
ip6tables -N OPERADORES6
ip6tables -A OPERADORES6 -p tcp -s 2001:db8:31::/64 -d 2001:db8:20::/64 --dport 1883 -j ACCEPT
ip6tables -A OPERADORES6 -p ipv6-icmp -j ACCEPT
ip6tables -A OPERADORES6 -j LOG --log-prefix "ACL-OPERADORES6 "
ip6tables -A OPERADORES6 -j DROP
ip6tables -I FORWARD -i Vlan31 -j OPERADORES6

# --- SNMPv3 para Zabbix (la imagen virtual no trae snmpd) ---
if ! command -v snmpd >/dev/null; then
  echo "nameserver 8.8.8.8" > /etc/resolv.conf
  DEBIAN_FRONTEND=noninteractive apt-get update -qq && DEBIAN_FRONTEND=noninteractive apt-get install -y -qq snmpd
fi
if command -v snmpd >/dev/null; then
  cat > /etc/snmp/snmpd.conf <<'CONF'
agentAddress udp:161
sysName SW3
sysDescr SONiC switch capa 3 (Defensa Civil)
createUser zabbix SHA AuthHuaicos2026 AES PrivHuaicos2026
rouser zabbix priv
CONF
  snmpd -Lf /var/log/snmpd.log -C -c /etc/snmp/snmpd.conf
fi
# --- Area 30 stub: SW3 sale al resto de la red por la ruta por defecto que le da R3 (ABR).
# Docker deja otra ruta por defecto por la red de gestion (eth0), que ganaria y mandaria el
# trafico por fuera del lab. Ya instalados los paquetes, se quita (la gestion es la misma subred).
ip route del default via 172.30.30.1 dev eth0 2> /dev/null

echo "SW3 listo"
