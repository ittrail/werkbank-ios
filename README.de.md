# Werkbank für iPhone und iPad

Damit behältst du die Sitzungen von [Claude Code](https://code.claude.com) auf deinen Rechnern von unterwegs im Blick, gibst Antworten und bedienst ihre Terminals. Die App ist eine
Fernbedienung für [Werkbank](https://github.com/ittrail/werkbank) auf dem PC oder den [Dienst ohne Fenster](https://github.com/ittrail/werkbank-headless). Auf dem iPhone selbst läuft
kein Claude. Dazu zeigt die App, wie viel von deinem Claude-Abo verbraucht ist, und startet Aufträge nach Zeitplan.

Sie braucht iOS oder iPadOS 18 und spricht Deutsch und Englisch. Verbindungen sind von Gerät zu Gerät verschlüsselt.

Das ist ein unabhängiges Projekt. Es gehört nicht zu Anthropic und wird von Anthropic nicht unterstützt.

**Website:** <https://werkbank.ittrail.at> · **English:** [README.md](README.md) · [Sicherheit](SECURITY.md) · [Mitarbeiten](CONTRIBUTING.md) · [Änderungen](CHANGELOG.md)

## So sieht es aus

<p>
  <img src="docs/bilder/board-de.webp" alt="Die Tafel: zwei Sitzungen, die dich brauchen, darunter die, die gerade arbeiten" width="24%">
  <img src="docs/bilder/history-de.webp" alt="Der Verlauf einer Sitzung mit einer Tabelle und einem angefangenen Auftrag" width="24%">
  <img src="docs/bilder/approval-de.webp" alt="Das Terminal einer Sitzung, die auf Freigabe wartet, mit großen Tasten für die Antworten" width="24%">
  <img src="docs/bilder/project-de.webp" alt="Die Dateien eines Projekts: Bilder und Dokumente" width="24%">
</p>

Alle Namen, Projekte und Texte auf den Bildern sind erfunden. Sie stammen aus dem Beispiel, das in der App steckt und ohne Verbindung läuft.

## Verbinden

1. Klick in Werkbank am PC unter „Verbindungen“ auf „Einladen“, oder ruf am Rechner ohne Bildschirm `werkbank pair` auf.
2. Tipp in der App auf „PC verbinden“ und scanne den QR-Code.
3. Vergleiche die sechs Ziffern und bestätige auf beiden Seiten.

Am PC legst du fest, welche Projekte das iPhone sieht und ob es nur ansehen oder auch arbeiten darf. **„Arbeiten“ heißt volle Macht:** Wer das iPhone in der Hand hat, kann über Agents und
Terminals alles, was dein Konto am PC kann. Sobald eine Verbindung „Arbeiten“ erlaubt, sperrt sich die App darum mit Face ID, Touch ID oder Gerätecode; ausschalten lässt sich das in den Einstellungen.

**Der öffentliche Proxy.** Voreingestellt ist der öffentliche Proxy, den die IT-Trail GmbH betreibt (`werkbank-proxy.ittrail.cloud`). Er bleibt bis auf Weiteres online, kann aber jederzeit
offline gehen. Eine Garantie für den Betrieb gibt es nicht. Wer unabhängig sein will, betreibt einen eigenen mit [werkbank-proxy](https://github.com/ittrail/werkbank-proxy); die App bekommt seine
Adresse mit der Einladung. Den Zugangscode des öffentlichen Proxys bringt die App mit. Er gehört zu diesem Proxy und ist kein Geheimnis.

## Aus dem Quelltext bauen

Du brauchst einen Mac mit Xcode 27, XcodeGen (`brew install xcodegen`), Node.js ab 22.12 und [Rust](https://rustup.rs) ab 1.95. Das Repo `werkbank-client-kern` liegt daneben: Von dort kommen
Verbindung, Texte und Gestaltung.

```sh
git clone https://github.com/ittrail/werkbank-client-kern.git
git clone https://github.com/ittrail/werkbank-ios.git
rustup target add aarch64-apple-ios aarch64-apple-ios-sim
(cd werkbank-client-kern && bau/ios.sh)      # baut den Kern, nur nach Änderungen dort
cd werkbank-ios
SIM="iPhone 17e" bau/bauen.sh sim            # Simulator; SIM nennt einen, den es bei dir gibt
bau/bauen.sh geraet                          # für Geräte, ohne Signatur
```

`Werkbank.xcodeproj`, die `Info.plist`-Dateien und `Rahmen/` entstehen beim Bauen und liegen nicht im Repo.

**Auf dein eigenes iPhone** kommt die App so: Ersetz die Kennung durch eine eigene, nenn dein Team und bau einmal. Danach öffnest du `Werkbank.xcodeproj` in Xcode und
startest dort auf dem Gerät.

```sh
grep -rl 'at\.ittrail\.werkbank' project.yml App Shared ShareExtension | xargs sed -i '' 's/at\.ittrail\.werkbank/<deine Kennung>/g'
export WERKBANK_TEAM=<deine Team-ID>
bau/bauen.sh sim
```

## Aufbau

| Ordner | Inhalt |
|---|---|
| `App/Core` | Stand, Wege, Einstellungen, Verlauf, Brücke zum Terminal, Übertragen |
| `App/Screens` | alle Ansichten; `RootView` entscheidet nach der Breite des Fensters |
| `App/Device` | Ausweis in der Secure Enclave, App-Sperre, Netz, Hintergrund |
| `Shared` | Bausteine der Gestaltung und was App und Teilen-Ziel gemeinsam brauchen |
| `ShareExtension` | „An Werkbank geben“ |
| `Terminal` | eigenes Swift-Paket mit der Terminalansicht |
| `texte` | Sätze, die nur diese App braucht, deutsch und englisch |

## Beispiel statt Verbindung

Die App bringt ein Beispiel mit erfundenen Daten mit. Für Bildschirmfotos und Prüfungen lässt es sich beim Start wählen:

```sh
xcrun simctl launch "iPhone 17e" at.ittrail.werkbank -demo voll -lang de -open session:demo-3
```

Szenen: `voll`, `viele`, `leer`, `offline`, `ziffern`, `warten`, `ansehen`, `zustaende`. Was `-open` kennt, steht in `App/Core/Launch.swift`. Auf echte Verbindungen wirken diese Werte nicht.

## Prüfen

```sh
SIM="iPhone 17e" bau/bauen.sh pruefen -only-testing:WerkbankTests      # Einheiten
SIM="iPhone 17e" bau/bauen.sh pruefen -only-testing:WerkbankUITests    # Wege, Barrierefreiheit, Tempo, alles am Beispiel
bau/echt.sh                                                                 # Kopplung und Arbeit mit einem echten Proxy und einer Werkbank auf diesem Mac
TLS=1 bau/echt.sh                                                           # dasselbe hinter TLS, mit guten, abgelaufenen, falschen und fremden Zertifikaten
```

`bau/echt.sh` prüft den Release-Bau. Es startet `probe/gegenstelle.mjs` aus werkbank-client-kern und legt die Bilder jedes Schritts nach `DerivedData/echt`. Der Einladungslink steht dabei nur in Dateien, nie in einer Ausgabe. Bei den Prüfungen der Barrierefreiheit lassen sich einzelne Ansichten wählen: `TEST_RUNNER_SICHTEN="projects,settings"`.

`PadTests` läuft nur am iPad: zwei Hälften mit je einer offenen Freigabe, Ziehen, Drehen, schmales Fenster und die Tasten einer angeschlossenen Tastatur. Esc kommt aus XCUITest im Simulator nicht an, geprüft ist ⌘., das am iPad dasselbe bedeutet.

Mit `TLS=1` macht `probe/tls.mjs` für jeden Lauf eine neue Prüfstelle. Sie kommt nur in den gewählten Simulator und danach wieder heraus; dabei leert `simctl keychain reset` dessen ganzen Schlüsselbund. In den Schlüsselbund des Macs gehört sie nie.

## Was iOS nicht erlaubt

- Verlässt man die App, bleibt die Verbindung nur noch kurz bestehen. Danach legt die App auf und verbindet sich beim Öffnen neu.
- Meldungen kommen ohne eigenen Server nur, wenn iOS die App von selbst weckt. Das kann lange dauern, und die App sagt das auch so.

## Die Repos

| Repo | Inhalt |
|---|---|
| [werkbank](https://github.com/ittrail/werkbank) | Das Programm mit Fenster, mit dem sich die App verbindet |
| [werkbank-headless](https://github.com/ittrail/werkbank-headless) | Der Dienst ohne Fenster für Windows, macOS und Linux |
| [werkbank-proxy](https://github.com/ittrail/werkbank-proxy) | Der Vermittler, über den die Geräte einander finden |
| [werkbank-client-kern](https://github.com/ittrail/werkbank-client-kern) | Der gemeinsame Rust-Kern der beiden Apps. Dort stehen auch Gestaltung und Schnittstelle |
| **werkbank-ios** (dieses) | Die App für iPhone und iPad |
| [werkbank-android](https://github.com/ittrail/werkbank-android) | Die App für Android |

## Lizenz

[MIT](LICENSE). Bibliotheken und Schriften anderer haben ihre eigenen Lizenzen: [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md). In der App stehen alle Texte unter „Lizenzen“.
