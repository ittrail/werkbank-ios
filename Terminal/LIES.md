# Terminal der Werkbank für iPhone und iPad

`TerminalKern` macht aus Bytes Zellen, `WerkbankTerminal` zeigt sie und nimmt Eingaben an. Die App braucht nur `TerminalModel`, `TerminalOutput` und `TerminalScreen(model:)`.

## Warum ein eigener Kern

SwiftTerm 1.99.6 lief über dieselben Ströme wie xterm.js am Desktop: 320 von 380 Bildschirmzeilen waren gleich, 60 nicht. Zeichen mit VS16 (⏺️ ✳️ ⚠️) und neuere Emoji sind dort zwei Spalten breit statt einer, und nach einem Wechsel der Größe bricht es anders um. Claude Code rechnet mit genau den Breiten, die der Rechner kennt; jede Abweichung verschiebt die Zeile. Darum ist der Kern eine Übertragung von xterm.js 6.0 (MIT, `Lizenzen/xterm.js-LICENSE.txt`), Zelle für Zelle dagegen geprüft, siehe `Pruefung/LIES.md`.

## Aufbau

- `Engine`: füttert das Terminal im eigenen Faden, die Oberfläche hat Vorrang. Meldet sich gebündelt. Von `reset` oder `resumed` bis `caughtUp` kommt Nachgereichtes: Es beantwortet nichts davon, und die Ansicht behält das alte Bild.
- `Reply`, `Lapse`: was Getipptes bedeutet, solange Claude fragt, und was verfällt, wenn ein Text in die Sperre danach gerät. Beide kennen weder Uhr noch Ansicht.
- `Canvas`: eine Ebene je sichtbarer Zeile, neu gezeichnet nur bei geändertem Inhalt. UIScrollView rollt.
- `Painter`, `Faces`, `Lines`: Farbregeln von xterm.js, Cascadia Mono, Strich- und Blockzeichen von Hand.
- `Hand`, `Typing`, `KeyBar`, `FindBar`, `Speech`: Finger und Maus, Tastaturen, Tastenleiste, Suche, VoiceOver.

Hinweis auf fremde Größe, Suche, Freigabeleiste und der Satz über Verfallenes liegen über dem Terminal und ändern die gemeldete Größe nicht. Die Tastatur ändert sie, einmal je Auf und Zu.

Bestimmt jemand anderes die Größe, steht das Bild in ganzer Breite da, Programme über den ganzen Schirm auch in ganzer Höhe, aber nie von selbst unter 6 Punkten Schrift (sie wachsen mit der Systemschrift). Darunter schiebt man zur Seite; mit zwei Fingern geht es bis zum ganzen Bild.

Wo die Tastatur steht, sagen die Meldungen des Systems (`Keyboard`). `keyboardLayoutGuide` stimmt in einer TabView von SwiftUI nicht, sobald die Tastatur steht (iOS 27.2). `-geruest app` baut die Probe so auf wie die App.

## Prüfen

```
swift test                                                   # Kern, auf dem Mac
cd Probe && xcodegen generate                                # Probe-App mit erfundener Ausgabe
xcodebuild test -project Probe.xcodeproj -scheme Probe -destination 'platform=iOS Simulator,name=Werkbank Terminal gross'
```

Die Probe-App startet mit `-szene claude|freigabe|fremd|ansehen|fremdansehen|zeichen|farben|links|schirm|lang|suche|flut|rollen`; `flut` und `rollen` messen und schreiben das Ergebnis als Zeile `MESSUNG` ins Protokoll. `-tastatur 1` klappt die Tastatur auf und zu, für Aufnahmen der Bewegung. `-rechner linux` spielt einen Rechner ohne ConPTY.

Ob nach dem Rollen jede Zeile wieder dasteht, zeigt nur das Bild, das der Schirm bekommt: Zeilen und VoiceOver wissen nichts davon, wenn einer Ebene ihr Bild fehlt. `testZeilenKommenWieder` vergleicht darum echte Schirmfotos, `testNachJedemRollenStehtAllesDa` das Bild des Bildservers mit frisch gezeichneten Zeilen.

XCUITest schickt auf iOS Esc, Return, Pos1, Ende, Bild und Entf gar nicht und Funktionstasten um eine versetzt. Die Hardware-Tasten prüft darum `AnsichtTests` ab dem Tastendruck von UIKit; auf einem echten Gerät mit Tastatur gehört das einmal von Hand gegengeprüft.

## Schriften

`NotoSansSymbols*-Werkbank.ttf` sind Auszüge der Zeichen, die Cascadia Mono fehlen (fontTools, `Pruefung/zeichen.py`).
