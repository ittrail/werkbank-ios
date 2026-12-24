#!/bin/bash
# Holt aus dem Nachbarordner werkbank-client-kern, was beide Apps teilen: Texte, Gestaltung (Farben, Zeichen, Schriften) und den gebauten Kern (Swift-Paket „WerkbankKern“).
# Beides landet in Rahmen/ und nicht im Repo. Texte, die nur iOS braucht, liegen hier unter texte/ und kommen dazu. Einen anderen Ort nennt KERN=<Ordner>. Den Kern baut dort bau/ios.sh.
set -euo pipefail
cd "$(dirname "$0")/.."
kern=${KERN:-../werkbank-client-kern} paket="${KERN:-../werkbank-client-kern}/ausgabe/ios"
[ -f "$kern/texte/de/app.json" ] || { echo "error: Keine Texte in $kern/texte. Liegt werkbank-client-kern daneben?"; exit 1; }
[ -f "$paket/STAND" ] || { echo "error: Kein gebauter Kern in $paket. Dort zuerst bau/ios.sh laufen lassen."; exit 1; }
[ -f "$paket/lizenzen/liste.tsv" ] || { echo "error: Dem Kern in $paket fehlen die Lizenztexte. Dort bau/ios.sh neu laufen lassen."; exit 1; }
mkdir -p Rahmen; rsync -a --delete "$kern/texte/" Rahmen/Texte/; cp -R texte/ Rahmen/Texte/; rsync -a --delete --exclude kotlin "$kern/gestaltung/" Rahmen/Gestaltung/
if ! cmp -s "$paket/STAND" Rahmen/WerkbankKern/STAND || [ "$paket/STAND" -nt Rahmen/WerkbankKern/STAND ]; then
  rm -rf Rahmen/neu; cp -RL "$paket" Rahmen/neu; rm -rf Rahmen/WerkbankKern; mv Rahmen/neu Rahmen/WerkbankKern
fi
echo "Kern $(cut -c1-7 Rahmen/WerkbankKern/STAND)"
