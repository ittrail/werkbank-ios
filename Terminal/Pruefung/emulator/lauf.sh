#!/bin/bash
# lauf.sh [erste Saat/1000=0] [Tausend=200] [Prozesse=6]: der Kern auf dem Mac gegen xterm.js, Zelle für Zelle, ohne Simulator. Vorher in Pruefung/ `npm ci`.
# Weicht etwas ab, stehen am Ende die Saaten; `node engen.mjs sw <Saat …>` kürzt sie auf das Nötigste.
set -euo pipefail
cd "$(dirname "$0")"; d=faelle; rm -rf $d
./bau.sh "" "$PWD/lauf"
node erzeuge.mjs $d "${1:-0}" "${2:-200}" 1000 "${3:-6}"
ls "$PWD/$d"/*.fall | xargs -P "${3:-6}" -n 4 ./lauf datei
node vergleich.mjs $d sw; rm -rf $d
