#!/bin/bash
# Prüft die App im Simulator gegen einen echten Proxy und eine echte Werkbank auf diesem Mac: koppeln, antworten, Dateien, Suche, Web-App, Abriss, Hintergrund, kein Netz,
# neuer Zugangscode, Teilen, Trennen. Braucht werkbank-client-kern mit fertiger Gegenseite (dort einmal: node pruefung/bauen.mjs). Vorher einmal bau/bauen.sh sim.
# Gebaut und geprüft wird, was ausgeliefert wird: BAU=Release ist die Vorgabe. Mit TLS=1 steht der Proxy hinter TLS, und es laufen die Prüfungen dafür.
# Ein anderer Ort: GEGEN=<Ordner>, ein anderer Simulator: SIM=<Name>, Bilder: BILDER=<Ordner>.
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="/opt/homebrew/bin:$PATH"
gegen=$(cd "${GEGEN:-../werkbank-client-kern}" && pwd) sim="${SIM:-Werkbank iPhone}" bilder="${BILDER:-DerivedData/echt}"
dir="$gegen/target/gegenstelle"
[ -f "$gegen/target/gegenseite.mjs" ] || { echo "error: Keine Gegenseite in $gegen/target. Dort zuerst: node pruefung/bauen.mjs"; exit 1; }
[ ! -S "$dir/steuer.sock" ] || { echo "error: Dort läuft schon eine Gegenstelle"; exit 1; }
node "$gegen/probe/gegenstelle.mjs" > /dev/null & seite=$!
# Ein Signal nur an die Kinder der eigenen Gegenstelle, jedes mit seiner Nummer. Ohne Nummer geschieht nichts.
kinder() { local k; [[ "${seite:-}" =~ ^[1-9][0-9]+$ ]] || return 0; for k in $(ps -ax -o pid=,ppid= | awk -v p="$seite" '$2 == p { print $1 }'); do kill "$1" "$k" 2>/dev/null || true; done; }
bote="" tls=""; trap 'kinder -CONT; kill $tls $seite $bote 2>/dev/null; wait $seite 2>/dev/null || true; [ -z "$tls" ] || xcrun simctl keychain "$udid" reset; xcrun simctl ui "$udid" content_size large; xcrun simctl ui "$udid" appearance light' EXIT # Prüfstelle, Schrift und Nacht gehören nur zu diesem Lauf
for _ in $(seq 100); do [ -S "$dir/steuer.sock" ] && break; sleep 0.2; done
faelle=RealTests udid=$(xcrun simctl list devices | grep -F "$sim (" | grep -oE '[0-9A-F-]{36}' | head -1)
if [ -n "${TLS:-}" ]; then
  faelle=TlsTests; curl -s --unix-socket "$dir/steuer.sock" http://x/link > /dev/null
  node "$gegen/probe/tls.mjs" "$(sed -nE 's#^werkbank://koppeln/127\.0\.0\.1:([0-9]+).*#\1#p' "$dir/link")" "$dir/tls" > "$dir/tls.json" & tls=$!
  for _ in $(seq 100); do [ -s "$dir/tls.json" ] && break; sleep 0.1; done; [ -s "$dir/tls.json" ] || { echo "error: TLS vor dem Proxy steht nicht"; exit 1; }
fi
xcrun simctl bootstatus "$udid" -b > /dev/null; xcrun simctl uninstall "$udid" at.ittrail.werkbank || true
xcrun simctl addmedia "$udid" Rahmen/Gestaltung/bilder/hammerschlag.png
xcrun simctl ui "$udid" appearance "${THEMA:-light}"; xcrun simctl ui "$udid" content_size "${SCHRIFT:-large}"
# Was nur simctl kann, wünscht sich die Prüfung über eine Datei: einen Link öffnen (sie nennt nur, in welcher Datei er steht, so kommt er in kein Protokoll) oder ein Gesicht zeigen.
melde() { xcrun simctl spawn "$udid" notifyutil "$@"; }
# Mit eingerichtetem Gesicht sperrt sich die App nach der Kopplung von selbst, wie auf einem echten Gerät
melde -s com.apple.BiometricKit.enrollmentChanged 1; melde -p com.apple.BiometricKit.enrollmentChanged
while sleep 0.3; do
  # Wie viele Leitungen die App gerade offen hält, sieht nur der Mac
  p=$(pgrep -f "$udid/.*/Werkbank.app/Werkbank" | head -1) || p=""; n=0; [ -z "$p" ] || n=$(lsof -nP -a -p "$p" -iTCP -sTCP:ESTABLISHED | grep -c 127.0.0.1) || true
  echo "$n" > "$dir/leitungen.neu"; mv "$dir/leitungen.neu" "$dir/leitungen"
  [ -f "$dir/wunsch" ] || continue
  w=$(cat "$dir/wunsch"); rm "$dir/wunsch"
  case $w in
    # Derselbe Link, nur führt er zum Port mit dem genannten Zertifikat. Zu diesem Namen verlangt der Kern TLS, wie zu jedem anderen Rechner
    tls-*) p=$(sed -nE "s#.*\"${w#tls-}\":([0-9]+).*#\1#p" "$dir/tls.json"); xcrun simctl openurl "$udid" "$(sed -E "s#koppeln/127\.0\.0\.1:[0-9]+#koppeln/proxy.localhost:$p#" "$dir/link")" ;;
    # Der Proxy selbst, ohne TLS davor, unter einem Namen, der nicht das eigene Gerät meint: einmal ohne Angabe, einmal ausdrücklich mit http://
    klartext) xcrun simctl openurl "$udid" "$(sed "s#koppeln/127.0.0.1:#koppeln/proxy.localhost:#" "$dir/link")" ;;
    klartext-http) xcrun simctl openurl "$udid" "$(sed -E "s#koppeln/127\.0\.0\.1:([0-9]+)#koppeln/http://proxy.localhost:\1/koppeln#" "$dir/link")" ;;
    stelle-eintragen) xcrun simctl keychain "$udid" add-root-cert "$dir/tls/stelle.pem" ;;
    ablaufen) [ -z "$tls" ] || kill -USR2 "$tls" ;;
    link*) xcrun simctl openurl "$udid" "$(cat "$dir/$w")" ;;
    # Proxy und PC antworten nicht mehr, die Leitung steht aber noch: So sieht ein Funkloch aus, bevor es jemand merkt
    einfrieren) kinder -STOP ;;
    auftauen) kinder -CONT ;;
    gesicht-richtig) melde -p com.apple.BiometricKit_Sim.pearl.match ;;
    gesicht-fremd) melde -p com.apple.BiometricKit_Sim.pearl.nomatch ;;
  esac || true
done > /dev/null 2>&1 & bote=$!
rm -rf "$bilder" DerivedData/echt.xcresult; r=0
# Einzelne Prüfungen: NUR="test01PairAndAskForTheCode test08BackgroundHangsUpAndComesBack". Die erste koppelt, ohne sie geht keine andere.
nur=(); for n in ${NUR:-}; do nur+=("-only-testing:WerkbankUITests/$faelle/$n"); done; [ ${#nur[@]} -gt 0 ] || nur=(-only-testing:"WerkbankUITests/$faelle")
[ -z "$tls" ] || export TEST_RUNNER_TLS=1
TEST_RUNNER_GEGENSTELLE="$dir" xcodebuild test -project Werkbank.xcodeproj -scheme WerkbankEcht -configuration "${BAU:-Release}" -derivedDataPath DerivedData -destination "platform=iOS Simulator,name=$sim" -resultBundlePath DerivedData/echt.xcresult \
  ARCHS=arm64 CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= "${nur[@]}" "$@" || r=$?
xcrun xcresulttool export attachments --path DerivedData/echt.xcresult --output-path "$bilder" > /dev/null || true
exit $r
