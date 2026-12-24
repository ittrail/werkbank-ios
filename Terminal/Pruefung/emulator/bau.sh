#!/bin/bash
# Baut den Prüflauf auf dem Mac, als ein Modul mit dem Kern: bau.sh [Ordner des Kerns] [Ziel] [weitere Schalter, etwa -sanitize=address oder -Onone]
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; kern=${1:-$here/../../Sources/TerminalKern}; out=${2:-$here/lauf}; shift 2 || true
swiftc -swift-version 6 -parse-as-library -O "$@" "$kern"/*.swift "$here"/*.swift -o "$out"
