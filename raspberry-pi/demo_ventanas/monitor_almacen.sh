#!/bin/bash
# Ventana 2: muestra cada segundo las fotos guardadas en la Pi (copia local de cada par).
ALMACEN=~/Desktop/NDVIPhotos/capturas
mkdir -p "$ALMACEN"
antes=-1
while true; do
  n=$(ls "$ALMACEN" | wc -l)
  [ "$antes" -ge 0 ] && [ "$n" -gt "$antes" ] && nuevo=$(( $(date +%s) + 8 ))
  antes=$n
  salida=$(
    echo -e "\e[1mALMACENAMIENTO DE LA PI\e[0m   \e[90m$(date +%H:%M:%S)\e[0m"
    echo -e "\e[90m~/Desktop/NDVIPhotos/capturas\e[0m"
    echo
    aviso=""; [ "${nuevo:-0}" -gt "$(date +%s)" ] && aviso="  \e[33m<< NUEVO PAR\e[0m"
    echo -e "Pares guardados: \e[1m$n\e[0m   Espacio: $(du -sh "$ALMACEN" | cut -f1)$aviso"
    echo
    for d in $(ls -t "$ALMACEN" | head -4); do
      echo -e "\e[32m[carpeta] $d\e[0m"
      ls -l --block-size=K "$ALMACEN/$d" | awk 'NR>1 {printf "   %-10s %8s\n", $9, $5}'
    done
    echo
    df -h / | awk 'NR==2 {printf "Tarjeta SD: %s usados de %s (%s)\n", $3, $2, $5}'
  )
  clear
  echo "$salida"
  sleep 1
done
