#!/bin/bash
# Levanta el laboratorio completo en un solo paso: despliega desde cero, espera a SW3
# (SONiC), verifica todo con Ansible y arranca el sensor y Zabbix. Tarda unos 3 minutos.
# Uso: ./scripts/levantar.sh        (registro en resultados/levantar.log)
LAB=$(cd "$(dirname "$0")/.." && pwd)
LOG="$LAB/resultados/levantar.log"
mkdir -p "$LAB/resultados"
{
  echo "=== $(date '+%F %T') levantando el laboratorio ==="
  # Docker puede tardar unos segundos en estar listo al encender la maquina
  for i in $(seq 60); do docker info > /dev/null 2>&1 && break; sleep 2; done
  cd "$LAB/ansible" && ansible-playbook site.yml --tags desplegar,verificar,iniciar
  rc=$?
  echo "=== $(date '+%F %T') terminado, codigo $rc (0 = todo OK) ==="
  exit $rc
} 2>&1 | tee -a "$LOG"
exit ${PIPESTATUS[0]}
