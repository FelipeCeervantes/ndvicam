# Ventana 1: terminal para escribir el comando de captura (se carga con bash --rcfile).
[ -f ~/.bashrc ] && . ~/.bashrc
cd ~/Desktop/NDVIPhotos
capturar() { python3 ~/Desktop/NDVIPhotos/ndvicam_subir.py --sesion "${1:-demo}"; }
clear
echo -e "\e[1mCAPTURA NDVICam\e[0m"
echo
echo "Escribe el comando y presiona Enter:"
echo
echo -e "   \e[32mcapturar\e[0m"
echo
echo -e "\e[90m(equivale a: python3 ndvicam_subir.py --sesion demo)\e[0m"
echo
