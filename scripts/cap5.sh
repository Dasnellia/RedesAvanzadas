#!/bin/bash
# Corre la guía de pruebas del Capítulo 5 (pasos 1 a 4) y deja todo en resultados/.
# Uso: ./scripts/cap5.sh   (registro en resultados/cap5.log)
cd "$(dirname "$0")/.." || exit 1
mkdir -p resultados
paso() { echo; echo "##### $(date '+%T') $*"; }
{
paso "Paso 1: verificación, Ansible y MQTT base"
./scripts/verificar.sh > resultados/verificar-base.txt
grep -c FALLA resultados/verificar-base.txt
(cd ansible && ansible-playbook site.yml > ../resultados/ansible-verificacion.log 2>&1; echo "ansible rc=$?")
docker exec clab-huaicos-h3 timeout 8 mosquitto_sub -h 192.168.20.10 -u monitoreo -P Defensa2026 -t 'huaicos/#' -C 3 > resultados/mqtt-base.txt
wc -l resultados/mqtt-base.txt

paso "Paso 2: 4 escenarios x 10 repeticiones"
python3 scripts/experimentos.py 10 > resultados/experimentos.log 2>&1
echo "experimentos rc=$?"
python3 scripts/estadistica.py

paso "Paso 3: lluvia progresiva"
rm -f resultados/lluvia-resumen.txt
for b in 3 5; do
  ./scripts/bfd.sh $b
  for l in leve moderada intensa; do
    ./scripts/lluvia.sh $l
    sleep 5
    echo "=== lluvia=$l bfd=$b ===" | tee -a resultados/lluvia-resumen.txt
    ./scripts/medir.sh 60 resultados/lluvia-$l-bfd$b.csv | grep -E "Lecturas|Latencia" | tee -a resultados/lluvia-resumen.txt
    docker exec clab-huaicos-r2 Cli -p 15 -c "show bfd peers" >> resultados/lluvia-resumen.txt
  done
done
./scripts/lluvia.sh despejado
./scripts/bfd.sh 3

paso "Paso 4: IPv4 contra IPv6"
{
  echo "=== MICROONDAS IPv4 ==="; ./scripts/failover_microondas.sh 4
  echo "=== MICROONDAS IPv6 ==="; ./scripts/failover_microondas.sh 6
  echo "=== VRRP IPv4 ==="; ./scripts/failover_vrrp.sh 4
  echo "=== VRRP IPv6 ==="; ./scripts/failover_vrrp.sh 6
  echo "=== MQTT IPv6 ==="
  docker exec clab-huaicos-h3 timeout 8 mosquitto_sub -h 2001:db8:20::10 -u monitoreo -P Defensa2026 -t 'huaicos/#' -C 3
} > resultados/ipv4-vs-ipv6.txt 2>&1

paso "Empaquetar"
python3 -m zipfile -c resultados-cap5.zip resultados/
paso "FIN"
} 2>&1 | tee resultados/cap5.log
