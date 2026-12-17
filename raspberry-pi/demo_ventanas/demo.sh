#!/bin/bash
# Abre las 3 ventanas de la demo acomodadas en la pantalla de la Pi (1024x768).
D=~/Desktop/NDVIPhotos/demo_ventanas
RC=~/.config/openbox/lxde-pi-rc.xml

# Reglas de openbox (una sola vez): posicion y tamano de cada ventana por su titulo.
mkdir -p ~/.config/openbox
[ -f "$RC" ] || cp /etc/xdg/openbox/lxde-pi-rc.xml "$RC"
if ! grep -q "NDVI-1" "$RC"; then
  python3 - "$RC" <<'EOF'
import sys
ruta = sys.argv[1]
reglas = """
  <application title="NDVI-1*"><position force="yes"><x>0</x><y>36</y></position><size><width>512</width><height>330</height></size></application>
  <application title="NDVI-2*"><position force="yes"><x>512</x><y>36</y></position><size><width>512</width><height>330</height></size></application>
  <application title="NDVI-3*"><position force="yes"><x>0</x><y>396</y></position><size><width>1024</width><height>300</height></size></application>
"""
xml = open(ruta).read()
xml = xml.replace("</applications>", reglas + "</applications>", 1) if "</applications>" in xml else xml.replace("</openbox_config>", "<applications>" + reglas + "</applications>\n</openbox_config>", 1)
open(ruta, "w").write(xml)
EOF
  openbox --reconfigure
fi

lxterminal --title="NDVI-1 Comando" -e "bash --rcfile $D/comando_rc.sh" &
sleep 1
lxterminal --title="NDVI-2 Almacenamiento de la Pi" -e "bash $D/monitor_almacen.sh" &
sleep 1
lxterminal --title="NDVI-3 PocketBase" -e "python3 $D/monitor_pocketbase.py" &
