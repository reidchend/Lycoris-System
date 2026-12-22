#!/usr/bin/env bash
# Ejecuta las apps de Lycoris en Linux (desktop) con hot reload.
# Uso:
#   ./run_linux.sh pos
#   ./run_linux.sh hosteleria
#   ./run_linux.sh inventario
# En la terminal: r = hot reload, R = hot restart, q = salir.
set -e
cd "$(dirname "$0")"

APP="${1:-pos}"
case "$APP" in
  pos)        TARGET=lib/main_pos.dart ;;
  hosteleria) TARGET=lib/main_hosteleria.dart ;;
  inventario|inv) TARGET=lib/main.dart ;;
  *) echo "Uso: $0 [pos|hosteleria|inventario]"; exit 1 ;;
esac

# Ubuntu 26.04 + Wayland: el schema de gsettings del sistema ya no trae la
# clave 'antialiasing' y GTK3 aborta al leerla. X11 la lee del XSETTINGS del
# servidor y evita el crash.
export GDK_BACKEND="${GDK_BACKEND:-x11}"

exec flutter run -d linux -t "$TARGET"
