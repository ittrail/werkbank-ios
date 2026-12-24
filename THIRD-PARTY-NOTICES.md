# Third-party notices

The app itself is under the [MIT licence](LICENSE). All licence texts are in the app, in the settings under "Licences". The build
stops if one is missing.

| Part | Licence | Source |
|---|---|---|
| [werkbank-client-kern](https://github.com/ittrail/werkbank-client-kern) with its Rust packages | MIT; the packages mostly MIT, Apache-2.0, BSD and ISC, UniFFI MPL-2.0 | its [notices](https://github.com/ittrail/werkbank-client-kern/blob/main/THIRD-PARTY-NOTICES.md) |
| Terminal in `Terminal/`, own code modelled on xterm.js | MIT, [text](Terminal/Sources/WerkbankTerminal/Lizenzen) | <https://github.com/xtermjs/xterm.js> |
| D-DIN (Datto Inc.) | SIL Open Font License 1.1 | <https://github.com/amcchord/datto-d-din> |
| Cascadia Mono (Microsoft) | SIL Open Font License 1.1 | <https://github.com/microsoft/cascadia-code> |
| Noto Sans Symbols (Google), an extract | SIL Open Font License 1.1 | <https://github.com/notofonts/symbols> |

The core, D-DIN and the texts are not in this repository, `bau/kern.sh` copies them from the folder next to it. The terminal brings
Cascadia Mono, unchanged, and extracts of Noto Sans Symbols with the characters that Cascadia Mono lacks.
