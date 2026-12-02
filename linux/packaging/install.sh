#!/usr/bin/env bash
# Installs ELM327 OBD for the current user (no root needed):
#   app      -> ~/.local/opt/elm327obd
#   launcher -> ~/.local/share/applications/elm327obd.desktop
#   icon     -> ~/.local/share/icons/hicolor/256x256/apps/elm327obd.png
# Run ./install.sh --uninstall to remove it again.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
DEST="$HOME/.local/opt/elm327obd"
APPS="$HOME/.local/share/applications"
ICONS="$HOME/.local/share/icons/hicolor/256x256/apps"

if [[ "${1:-}" == "--uninstall" ]]; then
  rm -rf "$DEST" "$APPS/elm327obd.desktop" "$ICONS/elm327obd.png"
  update-desktop-database "$APPS" >/dev/null 2>&1 || true
  echo "ELM327 OBD removed. Your recordings and reports in ~/Documents/ELM327 OBD were kept."
  exit 0
fi

mkdir -p "$DEST" "$APPS" "$ICONS"
rm -rf "$DEST"/*
cp -r "$HERE/bundle/." "$DEST/"
cp "$HERE/elm327obd.png" "$ICONS/elm327obd.png"
sed "s|@EXEC@|$DEST/elm327obd|" "$HERE/elm327obd.desktop" > "$APPS/elm327obd.desktop"
update-desktop-database "$APPS" >/dev/null 2>&1 || true
gtk-update-icon-cache "$HOME/.local/share/icons/hicolor" >/dev/null 2>&1 || true

echo "ELM327 OBD installed. Start it from your app menu, or run: $DEST/elm327obd"
if ! id -nG | grep -qwE 'uucp|dialout'; then
  echo "Note: for USB/serial adapters add yourself to the serial group, then log in again:"
  echo "  sudo usermod -aG uucp \$USER     # Arch"
  echo "  sudo usermod -aG dialout \$USER  # Debian/Ubuntu/Fedora"
fi
