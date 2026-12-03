# Red de alerta temprana ante huaicos (v4)

Proyecto Integrador, Redes Avanzadas 2026-2. Laboratorio en containerlab con routers Nokia SR Linux y Arista cEOS, switches Cisco IOL L2 (SW1, SW2), un switch de capa 3 SONiC (SW3) y hosts Alpine Linux, en doble pila IPv4 e IPv6. Validado en WSL Ubuntu el 21 nov 2026.

## Guías

Para entender y replicar el lab paso a paso: [`guia/00-INICIO.md`](guia/00-INICIO.md) (y 01 topología, 02 configuración, 03 pruebas de uso, 04 errores y soluciones; también en PDF).

## El caso

Un sensor en una quebrada mide la lluvia y el nivel del rio y envia una lectura por segundo, por MQTT, al broker del Centro de Operaciones de Emergencia (COE). Desde el COE, la estacion de monitoreo de Defensa Civil recibe esas lecturas para decidir si alerta a la poblacion.

La quebrada llega al COE por un enlace de microondas, que la lluvia degrada. El respaldo es un enlace satelital hacia Defensa Civil y de ahi fibra al COE. BFD detecta cuando la microondas deja de pasar trafico aunque la interfaz siga arriba, y VRRP evita que el COE quede aislado si cae su router.

Tecnologias: OSPFv2 y OSPFv3 multiarea (area 0 = WAN y COE, area 10 = quebrada, area 30 stub = Defensa Civil, con R1 y R3 como ABR y resumen 192.168.30.0/23 en R3), BFD, VRRPv3, doble pila IPv4 e IPv6, VLAN de acceso, switch de capa 3 SONiC con ruteo entre VLAN y ACL (SW3), MQTT como aplicacion y monitoreo con Zabbix por SNMP.

## Equipos

| Sede | Router | Switch | Host |
|---|---|---|---|
| Quebrada | R1, Nokia SR Linux 24.10 | SW1, Cisco IOL L2 | h1, sensor (Alpine) |
| COE | R2 (maestro) y R4 (respaldo), Arista cEOS 4.32 | SW2, Cisco IOL L2 | h2, broker Mosquitto (Alpine) |
| Defensa Civil | R3, Nokia SR Linux 24.10 | SW3, switch de capa 3 SONiC 202411 | h3, monitoreo (VLAN 30) y h4, operadores (VLAN 31) |

SW3 es un switch de capa 3 con **SONiC** (el sistema abierto de switches de centro de datos que usan Microsoft, Dell y otros; imagen `docker-sonic-vs:202411`, gratuita). Enruta entre la VLAN 30 y la 31 con SVIs, es router interno del area 30 (stub) y habla OSPFv2 (MD5) y OSPFv3 con R3 por un puerto ruteado (Ethernet0) y filtra a los operadores: solo MQTT al broker y ping. `configs/sw3-sonic/arranque.sh` lo configura solo al desplegar (tarda 1 a 2 min). Trampas resueltas: la CLI pide `sudo` (se crea uno), los enlaces eth1-3 quedan abajo tras configurar los puertos (se levantan), IPv6 viene sin reenvio, FRR viene sin ospfd/ospf6d y sin snmpd (se instala), y la ACL propia de SONiC no se aplica en el switch virtual (el filtro va en iptables del switch).

R2 y R4 son Arista porque SR Linux en contenedor no trae VRRP en ningun chasis (7220 D2L, D3L, H2).

## Requisitos

* WSL Ubuntu o VM con Docker y containerlab (probado con containerlab 0.81.1).
* Imagenes: `ghcr.io/nokia/srlinux:24.10`, `ceos:4.32.0F`, `vrnetlab/cisco_iol:L2-17.12.01`, `docker-sonic-vs:202411`, `alpine:latest`.
* SONiC sin cuenta: `curl -L -o docker-sonic-vs.gz "https://sonic-build.azurewebsites.net/api/sonic/artifacts?branchName=202411&platform=vs&target=target/docker-sonic-vs.gz"`, luego `docker load < docker-sonic-vs.gz` y `docker tag docker-sonic-vs:latest docker-sonic-vs:202411`.
* Internet desde los hosts: instalan Mosquitto y herramientas con `apk` al arrancar. Usan el DNS 8.8.8.8 porque el DNS interno de Docker no llega a la red de containerlab en WSL.
* Imagenes de Zabbix 7.0 LTS: `zabbix/zabbix-server-pgsql:alpine-7.0-latest`, `zabbix/zabbix-web-nginx-pgsql:alpine-7.0-latest` y `postgres:16`.
* Memoria: el lab con Zabbix usa unos 5.5 GB. En WSL conviene `memory=14GB` en `.wslconfig` (luego `wsl --shutdown`).

## Puesta en marcha

```bash
cd lab-huaicos-v4
sudo containerlab deploy -t huaicos.clab.yml
# esperar 1 a 2 minutos a que arranquen SR Linux, cEOS e IOL
./scripts/verificar.sh      # OSPF, BFD, VRRP, pings IPv4/IPv6 y ruta del sensor
./scripts/iniciar.sh        # latencia satelital (300 ms por sentido) + arranque del sensor
./scripts/monitoreo.sh      # ver las lecturas en vivo desde Defensa Civil
python3 scripts/zabbix_config.py   # configura Zabbix: equipos, sensor, alertas y tablero
```

Zabbix: http://localhost:8080 (Admin / zabbix) > Dashboards > Red de alerta ante huaicos.

Destruir: `sudo containerlab destroy -t huaicos.clab.yml --cleanup`

## Direccionamiento

| Enlace | Interfaces | IPv4 | IPv6 | Costo OSPF |
|---|---|---|---|---|
| Microondas (principal) | R1 e1-1, R2 Et1 | 10.0.12.0/30 | 2001:db8:12::/64 | 10 |
| Satelite (respaldo) | R1 e1-2, R3 e1-1 | 10.0.13.0/30 | 2001:db8:13::/64 | 100 |
| Fibra | R3 e1-2, R4 Et2 | 10.0.34.0/30 | 2001:db8:34::/64 | 100 |
| R3 a SW3 (puerto ruteado) | R3 e1-3, SW3 Ethernet0 | 10.0.33.0/30 | 2001:db8:33::/64 | 1 lado R3; el de SW3 lo calcula FRR |

| LAN | VLAN | IPv4 | IPv6 | Gateway |
|---|---|---|---|---|
| Quebrada | 10 | 192.168.10.0/24 | 2001:db8:10::/64 | R1 .1 / ::1 |
| COE | 20 | 192.168.20.0/24 | 2001:db8:20::/64 | VRRP .1 / ::1 (R2 .2 prioridad 110, R4 .3 prioridad 100) |
| Defensa Civil, monitoreo | 30 | 192.168.30.0/24 | 2001:db8:30::/64 | SVI de SW3 .1 / ::1 |
| Defensa Civil, operadores | 31 | 192.168.31.0/24 | 2001:db8:31::/64 | SVI de SW3 .1 / ::1 (con ACL) |

Hosts: h1 .10.10, h2 .20.10, h3 .30.10 (e IPv6 equivalentes ::10).

## Scripts

| Script | Que hace |
|---|---|
| `verificar.sh` | Vecinos OSPF, BFD, VRRP, pings y traceroute |
| `iniciar.sh [4\|6]` | Retardo satelital y arranque del sensor |
| `lluvia.sh despejado\|leve\|moderada\|intensa\|corte` | Perdida y retardo en los dos extremos de la microondas (5, 20, 50 y 100 %) |
| `bfd.sh 3\|5\|sin` | Cambia BFD en R1 y R2 a la vez |
| `medir.sh <seg> <csv>` | Lecturas recibidas en el broker y su latencia |
| `monitoreo.sh [4\|6]` | Lecturas en vivo desde Defensa Civil (usuario `monitoreo`) |
| `failover_microondas.sh [4\|6]` | Corta la microondas y cuenta los pings perdidos |
| `failover_vrrp.sh [4\|6]` | Congela R2 (`docker pause`) y mide cuanto tarda R4 en tomar el gateway |
| `crecida.sh on\|off` | El sensor manda nivel del rio sobre 200 cm: dispara la alerta de huaico en Zabbix |
| `zabbix_config.py` | Configura Zabbix por su API (se puede correr de nuevo sin duplicar) |
| `zabbix_telegram.py <token> [chat]` | Manda las alertas de Zabbix a un chat de Telegram |
| `experimentos.py [reps] [escenarios]` | Repite las pruebas y guarda cada corrida en `resultados/experimentos.csv` |
| `estadistica.py` | Promedio, desviacion y grafico de los experimentos |
| `puente-zabbix.sh` | Corre dentro de h3: pasa cada lectura MQTT a Zabbix con zabbix_sender |
| `capturas.sh [microondas\|vrrp\|sinbfd\|todo]` | Provoca cada escenario mientras captura con tcpdump; deja los .pcap en `capturas/` |
| `analizar.py` | Lee las capturas con tshark y genera `capturas/resumen.md` y `capturas/figuras/` |
| `levantar.sh` | Despliega el lab y espera a que todo converja |
| `cap5.sh` | Corre las pruebas del capitulo 5 del informe y deja `resultados-cap5.zip` |
| `cap5-repetir.sh` | Repite BFD x5 con lluvia y la microondas en IPv6, con la red estable antes de cada prueba |
| `lluvia-repetir.sh` | Lluvia leve, moderada e intensa con BFD x3 y x5 (datos de la Tabla 5.3) |
| `prueba-zabbix.py` | Comprueba SNMPv3 de los 7 equipos, las lecturas del sensor y cuanto tarda la alerta de crecida |
| `sensor.sh` | Programa del sensor que corre dentro de h1 |
| `grafico-topologia.py` | Dibuja `docs/topologia.png` |

El grafico de containerlab con los nodos ordenados como la Figura 4.2 esta en `docs/grafico-clab/`: `cd docs/grafico-clab && python3 -m http.server 50080` y abrir http://localhost:50080.

## Resultados de la validacion (21 nov 2026)

| Prueba | Resultado |
|---|---|
| Corte de la microondas, sin BFD | 32.7 s sin conectividad (dead timer de OSPF) |
| Corte de la microondas, con BFD 1 s x 3 | 2.2 a 3.2 s |
| Falla de R2 (VRRP) | R4 toma el gateway; recuperacion en unos 4 s |
| Lluvia moderada (20 % por sentido), BFD x3 | 98 % de lecturas, latencia promedio 233 ms, maxima 3.2 s, 0 caidas de BFD en 60 s |
| Lluvia moderada, BFD x5 | 98 % de lecturas, latencia promedio 117 ms, maxima 0.7 s, 0 caidas de BFD en 60 s |

## Hallazgos para el analisis

1. **BFD minimo de 1 s en SR Linux virtual.** El modelo lo dice: "Minimum value is 1000000 on this platform". Por eso BFD detecta en 3 s (1 s x 3) y no en milisegundos como en hardware. Aun asi reduce el corte unas 10 veces.
2. **TCP se queda callado despues de los cortes.** Tras varios cortes seguidos, la red se recupero en segundos, pero el sensor tenia el temporizador de retransmision de TCP en 41 s y 104 s (retroceso exponencial). La aplicacion puede tardar mucho mas que la red en volver.
3. **La convergencia de OSPF suma tiempo.** Bajar los temporizadores de SPF y LSA solo recorto unos 0.5 s: el resto es recalculo e instalacion de rutas en los routers virtuales.
4. **cEOS: shutdown arrastra a otro cEOS.** Hacer `shutdown` en la interfaz de R2 hacia SW2 dejaba sin enlace tambien la de R4. Por eso la prueba de VRRP congela R2 con `docker pause`, que ademas simula mejor un router colgado.
5. **El gateway virtual de Arista no responde ping**, pero contesta ARP y reenvia el trafico. Se verifica con `show vrrp brief`.
6. **BFD evita una falsa alarma en Zabbix.** Con BFD, un corte de la microondas deja unos 10 s sin lecturas y no alcanza el umbral de 30 s; sin BFD, Defensa Civil recibe la alerta "Sin lecturas" a los 31 s.

## Seguridad

| Que | Como | Como se comprobo |
|---|---|---|
| OSPFv2 autenticado | MD5 con clave `Huaicos2026` en los 4 enlaces OSPF (keychain en Nokia, `message-digest-key` en Arista) | Los Hello llevan autenticacion criptografica (tipo 2); con una clave distinta Arista descarta los paquetes de Nokia ("Authentication key mismatch") y la adyacencia cae |
| SNMPv3 en vez de `public` | Usuario `zabbix`: SHA + AES-128 en Nokia y Arista; solo SHA en los IOL (esa imagen no trae cifrado) | La comunidad `public` ya no responde en ningun equipo; Zabbix sigue leyendo los 7 por SNMPv3 |
| MQTT sin anonimos | Usuario y clave por equipo y permisos por tema (`configs/mosquitto.acl`): el sensor solo publica, Defensa Civil solo lee | Un cliente anonimo recibe "not authorised"; un mensaje publicado por Defensa Civil no llega a nadie |

Claves del laboratorio (solo para el lab): MQTT `sensor/Quebrada2026`, `monitoreo/Defensa2026`, `coe/Coe2026`; SNMPv3 `zabbix`, auth `AuthHuaicos2026`, priv `PrivHuaicos2026`.

Pendiente: OSPFv3 sigue sin autenticacion (necesita IPsec o el trailer de autenticacion, que no se probo entre fabricantes).

## Operacion con Ansible

```bash
cd ansible
ansible-playbook site.yml                                      # verifica la red y deja un reporte
ansible-playbook site.yml --tags desplegar,verificar,iniciar   # despliega desde cero, verifica y arranca todo
ansible-playbook site.yml --tags experimentos -e reps=10       # corre las pruebas y la estadistica (~1 h)
```

Cada fabricante se verifica con su propio modulo: `nokia.srlinux.cli` (JSON-RPC), `arista.eos.eos_command` y `cisco.ios.ios_command` (SSH). El reporte queda en `resultados/verificacion-<fecha>.md`. Requiere `sudo apt install ansible` y `ansible-galaxy collection install nokia.srlinux arista.eos cisco.ios ansible.netcommon`.

## Avisos por Telegram

```bash
python3 scripts/zabbix_telegram.py <token del bot> [chat id]
```

Crea la accion "Avisar a Defensa Civil por Telegram": manda al chat las alertas del sensor (huaico, sin lecturas) y las de la red con severidad Alta o mayor, y avisa cuando se resuelven. El token se pide a @BotFather en Telegram.

## Monitoreo con Zabbix

Zabbix 7.0 LTS corre dentro del lab, en la red de gestion (172.30.30.0/24), con tres nodos: base de datos (.51), servidor (.52) y web (.53, publicada en el puerto 8080).

| Que vigila | Como | Plantilla |
|---|---|---|
| R1 y R3 (Nokia) | SNMPv3 (SHA + AES-128) | Network Generic Device by SNMP (Zabbix no trae plantilla de Nokia) |
| R2 y R4 (Arista) | SNMPv3 (SHA + AES-128) | Arista by SNMP |
| SW1 a SW3 (Cisco) | SNMPv3 solo SHA, en la VRF de gestion | Cisco IOS by SNMP |
| Sensor de la quebrada | h3 se suscribe al broker y manda cada lectura con zabbix_sender | Items `nivel.cm` y `lluvia.mm` |

Alertas propias:

| Alerta | Condicion | Severidad |
|---|---|---|
| Alerta de huaico: nivel del rio sobre 200 cm | Nivel minimo de los ultimos 10 s >= 200 cm | Desastre |
| Sin lecturas de la quebrada por mas de 30 s | Ninguna lectura en 30 s (`nodata`) | Media |

Validado el 22 nov 2026: `crecida.sh on` dispara la alerta de huaico; un corte de la microondas de 40 s **con BFD no dispara** "Sin lecturas" (el hueco es de unos 10 s), y **sin BFD salta a los 31 s** y se resuelve sola al volver el enlace.

IP de gestion fijas: R1 .21, R2 .22, R3 .23, R4 .24, SW1 .31, SW2 .32, SW3 .33, h1 .41, h2 .42, h3 .43.

## Capturas con Wireshark

Requiere `sudo apt install tcpdump tshark`. Las capturas ya tomadas estan en `capturas/`, con la guia `capturas/GUIA-WIRESHARK.md` (que filtro y que frame mostrar de cada una).

```bash
./scripts/capturas.sh todo      # unos 4 minutos: corte con BFD, VRRP y corte sin BFD
python3 scripts/analizar.py     # cifras y graficos desde los .pcap
```

Desde Windows se abren en `\\wsl$\Ubuntu-24.04\home\usuario\Vida personal\Redes avanzadas\Proyecto final\lab-huaicos-v4\capturas`.

| Cifra (de los paquetes) | Con BFD | Sin BFD |
|---|---|---|
| OSPF anuncia el cambio por el satelite | 2.97 s | 41.42 s |
| Primera lectura MQTT por el satelite | 10.05 s | 57.49 s |

VRRP: del ultimo anuncio de R2 al primero de R4 pasan 3.00 s, y R4 manda un ARP gratuito por 192.168.20.1.

## Acceso

| Equipo | Acceso |
|---|---|
| R1, R3 (Nokia) | `docker exec -it clab-huaicos-r1 sr_cli` |
| R2, R4 (Arista) | `docker exec -it clab-huaicos-r2 Cli` |
| Switches IOL | `ssh admin@clab-huaicos-sw1` (admin / admin) |
| Hosts | `docker exec -it clab-huaicos-h1 sh` |
