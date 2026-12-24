#!/bin/bash
# Baut am Mac. Aufruf: bau/bauen.sh sim | geraet | pruefen [xcodebuild-Werte …]
# Unsigniert: im Simulator ad hoc (sonst gibt es dort keinen Schlüsselbund), fürs Gerät gar nicht.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="/opt/homebrew/bin:$PATH"
was=${1:-sim}; shift || true
bash bau/kern.sh
xcodegen generate --quiet
gemeinsam=(-project Werkbank.xcodeproj -scheme Werkbank -derivedDataPath DerivedData)
sim="${SIM:-Werkbank iPhone}"
case $was in
  sim) xcodebuild build -quiet "${gemeinsam[@]}" -destination "platform=iOS Simulator,name=$sim" CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= "$@" ;;
  geraet) xcodebuild build -quiet "${gemeinsam[@]}" -configuration Release -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO "$@" ;;
  pruefen) xcodebuild test "${gemeinsam[@]}" -destination "platform=iOS Simulator,name=$sim" CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= "$@" ;;
  *) echo "sim, geraet oder pruefen"; exit 2 ;;
esac
