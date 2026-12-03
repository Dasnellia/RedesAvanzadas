# Laboratorio de huaicos (v4) en la máquina virtual

Guía para levantar el laboratorio y correr todas las pruebas del informe en la VM de VirtualBox
(Ubuntu 24.04). Esta copia ya trae los ajustes que necesita la VM:

- los scripts usan `docker` y `containerlab` **sin sudo** (el usuario debe estar en los grupos `docker` y `clab_admins`);
- la red de gestión no usa IPv6 (con Docker 29 daba el error *failed to set IPv6 gateway: file exists*);
- tras el despliegue se vuelve a aplicar el usuario SNMPv3 de los Arista (cEOS lo pierde al arrancar);
- incluye `cap5.sh`, `cap5-repetir.sh`, `lluvia-repetir.sh` y `prueba-zabbix.py` para el capítulo 5.

## 0. Antes de prender la VM (en Windows)

VirtualBox **no puede usar la aceleración del procesador si Hyper-V está activo** (lo activan WSL2 y
Docker Desktop). En ese modo los routers tardan más de 15 minutos en arrancar y los tiempos medidos no
sirven. En el registro de la VM se ve como `VT-x is not available, fall back to NEM`.

1. PowerShell **como administrador**: `bcdedit /set hypervisorlaunchtype off`
2. Reiniciar Windows.
3. Recursos de la VM (con la VM apagada): **8 núcleos y 10 GB** como mínimo (el lab con Zabbix usa ~5,5 GB).

Para volver a usar WSL2 después: `bcdedit /set hypervisorlaunchtype auto` y reiniciar.

## 1. Requisitos dentro de la VM (una sola vez)

```bash
sudo apt install -y ansible sshpass tcpdump python3-pip python3-matplotlib
ansible-galaxy collection install community.general
sudo usermod -aG docker,clab_admins $USER        # luego cerrar sesión y volver a entrar
ansible-galaxy collection install nokia.srlinux arista.eos cisco.ios ansible.netcommon
pip install --user --break-system-packages ansible-pylibssh
```

Imágenes que deben aparecer en `docker images`:

| Imagen | De dónde |
|---|---|
| `ghcr.io/nokia/srlinux:24.10` | `docker pull ghcr.io/nokia/srlinux:24.10` |
| `ceos:4.32.0F` | material del curso (Semana 5): `docker import <archivo cEOS de la Semana 5> ceos:4.32.0F` |
| `vrnetlab/cisco_iol:L2-17.12.01` | material del curso (Semana 8) |
| `docker-sonic-vs:202411` | ver abajo (**tiene que ser la 202411**, la `latest`/master no arranca) |
| `alpine:latest`, `postgres:16`, `zabbix/zabbix-server-pgsql:alpine-7.0-latest`, `zabbix/zabbix-web-nginx-pgsql:alpine-7.0-latest` | `docker pull ...` |

SONiC 202411:

```bash
curl -L -o docker-sonic-vs.gz "https://sonic-build.azurewebsites.net/api/sonic/artifacts?branchName=202411&platform=vs&target=target/docker-sonic-vs.gz"
docker load < docker-sonic-vs.gz
docker tag docker-sonic-vs:latest docker-sonic-vs:202411
```

## 2. Levantar el laboratorio (~5 min)

```bash
cd lab-huaicos-v4
./scripts/levantar.sh
```

La última línea debe decir `codigo 0 (0 = todo OK)`. Si falla, limpiar y repetir:

```bash
containerlab destroy -t huaicos.clab.yml --cleanup
docker network rm huaicos-mgmt
./scripts/levantar.sh
```

## 3. Pruebas del informe

| Paso | Comando | Qué deja | Tiempo |
|---|---|---|---|
| Verificación | `./scripts/verificar.sh` | Vecinos OSPF, BFD, VRRP, pings, ACL, multiárea (no debe salir ninguna FALLA) | 1 min |
| Ansible | `cd ansible && ansible-playbook site.yml; cd ..` | `resultados/verificacion-<fecha>.md` | 1 min |
| Zabbix | `python3 scripts/prueba-zabbix.py` | `resultados/zabbix/prueba-zabbix.md` (equipos por SNMPv3, lecturas, tiempo de la alerta de crecida) | 2 min |
| Capítulo 5 | `./scripts/cap5.sh` y luego `./scripts/cap5-repetir.sh` | `resultados-cap5.zip` con todo lo de la guía | ~1 h 15 min |
| Lluvia | `./scripts/lluvia-repetir.sh` | Lecturas con lluvia leve, moderada e intensa con BFD x3 y x5 (Tabla 5.3) | ~20 min |
| Capturas | `./scripts/capturas.sh todo` y `python3 scripts/analizar.py` | `capturas/*.pcap`, `capturas/resumen.md` y `capturas/figuras/` | ~5 min (pide la clave de sudo para tcpdump) |

Durante el capítulo 5 no usar la computadora para otra cosa: los tiempos se miden en segundos.

Pantallazos de Zabbix (en el navegador de la VM): `http://localhost:8080`, usuario `Admin`, clave `zabbix`.

1. Monitoring > Hosts: los 7 equipos con SNMP en verde.
2. Dashboards > Red de alerta ante huaicos.
3. `./scripts/crecida.sh on`, esperar ~15 s, Monitoring > Problems (alerta *Desastre*), y luego `./scripts/crecida.sh off`.

## 4. Apagar

```bash
containerlab destroy -t huaicos.clab.yml --cleanup
```
