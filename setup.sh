#!/bin/sh
# Eenmalige installatie op Linux: Argox-driver (CUPS), printer en programmasnelkoppeling.
# EXPERIMENTEEL: geschreven zonder echte Linux-machine met printer; meld problemen.
# Gebruik:  sh setup.sh            (vraagt zelf om sudo waar nodig)
#           sh setup.sh --uri usb://Argox/OS-214%20plus?serial=...   (printer-URI zelf opgeven)
set -eu

ROOT=$(cd "$(dirname "$0")" && pwd)
PRINTER=${PRINTER:-Argox_OS-214}
PPD_NAME=${PPD_NAME:-argox_OS-214_plus_ppla.ppd}
URI=""
[ "${1:-}" = "--uri" ] && URI=${2:-}

say() { printf '\n== %s\n' "$1"; }
die() { printf '\nMISLUKT: %s\n' "$1" >&2; exit 1; }

command -v lpadmin >/dev/null 2>&1 || die "CUPS ontbreekt. Debian/Ubuntu: sudo apt install cups"
command -v python3 >/dev/null 2>&1 || die "python3 ontbreekt (sudo apt install python3)"
SUDO=""; [ "$(id -u)" -ne 0 ] && { command -v sudo >/dev/null 2>&1 || die "sudo ontbreekt"; SUDO="sudo"; }

say "Driver installeren"
TAR=$(ls "$ROOT"/drivers/ARGOX_Linux_Printer_Driver-*64-bit*.tar.gz 2>/dev/null | head -n 1 || true)
[ -n "$TAR" ] || die "Geen ARGOX_Linux_Printer_Driver-*.tar.gz in $ROOT/drivers"
[ "$(uname -m)" = "x86_64" ] || echo "LET OP: dit is het 64-bit x86-pakket; deze machine is $(uname -m)."
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
tar -xzf "$TAR" -C "$WORK"
DIR=$(find "$WORK" -maxdepth 2 -name install -type f -exec dirname {} \; | head -n 1)
[ -n "$DIR" ] || die "install-script niet gevonden in het pakket"
(cd "$DIR" && $SUDO bash ./install)
PPD=$(find /usr/share/cups/model -name "$PPD_NAME" 2>/dev/null | head -n 1 || true)
[ -n "$PPD" ] || die "PPD $PPD_NAME niet geinstalleerd (zie /usr/share/cups/model/argox)"
echo "PPD: $PPD"

say "Printer aanmaken"
if lpstat -p "$PRINTER" >/dev/null 2>&1; then
  echo "Printer $PRINTER bestaat al; die blijft staan."
else
  if [ -z "$URI" ]; then
    LIST=$(lpinfo -v 2>/dev/null | awk '{print $2}' | grep -E '^(usb|parallel)://' || true)
    ARGOX=$(printf '%s\n' "$LIST" | grep -i 'argox' || true)
    if [ "$(printf '%s\n' "$ARGOX" | grep -c .)" = 1 ]; then URI=$ARGOX
    else
      echo "Gevonden aansluitingen:"; printf '%s\n' "$LIST" | nl -w2 -s'  '
      printf "Nummer of volledige URI van de Argox (Enter = stoppen): "; read -r PICK
      [ -n "$PICK" ] || die "Geen aansluiting gekozen. Zet de printer aan en probeer opnieuw."
      case "$PICK" in *[!0-9]*) URI=$PICK ;; *) URI=$(printf '%s\n' "$LIST" | sed -n "${PICK}p") ;; esac
    fi
  fi
  [ -n "$URI" ] || die "Geen printer-URI"
  echo "URI: $URI"
  $SUDO lpadmin -p "$PRINTER" -E -v "$URI" -P "$PPD"
  echo "Printer $PRINTER aangemaakt."
fi

say "Programmasnelkoppeling"
APPS="$HOME/.local/share/applications"
mkdir -p "$APPS"
cat > "$APPS/argox-label.desktop" <<DESK
[Desktop Entry]
Type=Application
Name=Argox Label
Comment=Tekstlabels afdrukken op de Argox OS-214
Exec=sh "$ROOT/start.sh"
Icon=$ROOT/logo.png
Terminal=false
Categories=Utility;
DESK
chmod +x "$APPS/argox-label.desktop"
echo "Staat nu in je programmamenu als 'Argox Label'."

printf '\nKlaar. Start met: sh %s/start.sh\n' "$ROOT"
printf "Doorlopend materiaal? Zie README (media-grootte via -o media=Custom...).\n"
