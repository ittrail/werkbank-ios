# Vergleich mit xterm.js

Der Kern des Terminals (`Sources/TerminalKern`) überträgt den Teil von xterm.js 6.0, der Bytes zu Zellen macht. Hier steht, womit das belegt ist.

- `stroeme.mjs`: erfundene Ausgaben (Claude Code, Farben, Breiten, Rollbereiche, Umbruch, 12 000 Zeilen Verlauf).
- `abbild.mjs`: schickt einen Strom durch xterm.js mit den Einstellungen des Desktops und schreibt jede Zelle auf. `windows: false` im Strom lässt ConPTY weg, wie bei Rechnern mit Linux und macOS. Drei Fehler von xterm.js sind dort berichtigt und benannt.
- Ausgenommen ist ein vierter Fehler: `ESC # 8` bei relativem Ursprung füllt in xterm.js je nach Schirm andere Zeilen. `zufall.mjs` schaltet den Ursprung vorher zurück, `testPruefmusterFuelltDenGanzenSchirm` prüft den Fall einzeln.
- `schreiben.mjs`: schreibt daraus die Vorlagen für `testVorlagen`.
- `zufall.mjs`: erzeugt beliebig viele Zufallsströme für `testZufall`.

```
npm ci
node schreiben.mjs
node zufall.mjs ausgabe/zufall 40000 4711
cd .. && WERKBANK_ZUFALL=$PWD/Pruefung/ausgabe/zufall swift test
```

`emulator/` prüft dasselbe ohne Xcode-Projekt und ohne Simulator, mit Hunderttausenden Fällen in wenigen Minuten: Zufallsfolgen mit fester Saat, zufällig zerschnitten, mit Größenwechseln dazwischen.

```
cd emulator
./lauf.sh 0 200              # Saaten 0 bis 199 999
node engen.mjs sw 12345      # eine gemeldete Abweichung auf das Nötigste kürzen
./bau.sh "" "$PWD/lauf-a" -sanitize=address -g
```
