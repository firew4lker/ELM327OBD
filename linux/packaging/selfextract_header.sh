#!/bin/sh
# ELM327 OBD @VERSION@: a single-file Linux x86_64 executable.
#
# The app (a Flutter bundle) is packed below this script. The first run
# unpacks it into ~/.cache/elm327obd/@VERSION@-@HASH@ and starts it; later runs
# start it straight away.
#
#   ./elm327obd-@VERSION@-linux-x64.run              start the app
#   ./elm327obd-@VERSION@-linux-x64.run --extract D  unpack into folder D only
#   ./elm327obd-@VERSION@-linux-x64.run --clean      remove unpacked copies
#
# Needs a desktop with GTK 3 (any mainstream Linux desktop has it).
set -eu
SELF="$0"
CACHE_ROOT="${XDG_CACHE_HOME:-$HOME/.cache}/elm327obd"
DIR="$CACHE_ROOT/@VERSION@-@HASH@"

payload_line() { awk '/^__ELM327OBD_PAYLOAD__$/ { print NR + 1; exit 0 }' "$SELF"; }
unpack() { tail -n +"$(payload_line)" "$SELF" | tar -xz -C "$1"; }

case "${1:-}" in
  --extract)
    [ -n "${2:-}" ] || { echo "usage: $SELF --extract FOLDER" >&2; exit 2; }
    mkdir -p "$2" && unpack "$2"
    echo "Unpacked to $2 (run $2/elm327obd)"
    exit 0 ;;
  --clean)
    rm -rf "$CACHE_ROOT"
    echo "Removed $CACHE_ROOT"
    exit 0 ;;
esac

if [ ! -x "$DIR/elm327obd" ]; then
  mkdir -p "$CACHE_ROOT"
  TMP=$(mktemp -d "$CACHE_ROOT/.unpack.XXXXXX")
  unpack "$TMP"
  # Another copy may have unpacked meanwhile; keep whichever won.
  mv "$TMP" "$DIR" 2>/dev/null || rm -rf "$TMP"
  # Drop copies of other versions.
  for old in "$CACHE_ROOT"/*; do
    [ "$old" = "$DIR" ] || rm -rf "$old"
  done
fi
exec "$DIR/elm327obd" "$@"
__ELM327OBD_PAYLOAD__
