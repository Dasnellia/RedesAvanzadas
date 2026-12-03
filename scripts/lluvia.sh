#!/bin/bash
# Emula el efecto de la lluvia sobre el enlace de microondas R1-R2.
# Uso: ./lluvia.sh despejado|leve|moderada|intensa|corte
#
# Los valores de cada escenario son supuestos del experimento y deben
# justificarse en el informe con la literatura sobre atenuacion por lluvia.

LAB=clab-huaicos

case "$1" in
  despejado) LOSS=0;   DELAY=0ms   ;;
  leve)      LOSS=5;   DELAY=20ms  ;;
  moderada)  LOSS=20;  DELAY=50ms  ;;
  intensa)   LOSS=50;  DELAY=100ms ;;
  corte)     LOSS=100; DELAY=0ms   ;;
  *) echo "Uso: $0 despejado|leve|moderada|intensa|corte"; exit 1 ;;
esac

echo "Escenario '$1': perdida ${LOSS}% por sentido, retardo ${DELAY} en la microondas (R1 e1-1 y R2 eth1)"
containerlab tools netem set -n $LAB-r1 -i e1-1 --loss $LOSS --delay $DELAY > /dev/null
containerlab tools netem set -n $LAB-r2 -i eth1 --loss $LOSS --delay $DELAY > /dev/null
