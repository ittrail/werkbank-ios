/// Erfundene Ausgabe, so gesetzt wie die echter Programme
enum Samples {
  private static let e = "\u{1b}"
  private static func c(_ rgb: String, _ s: String) -> String { "\(e)[38;2;\(rgb)m\(s)\(e)[39m" }
  private static func pad(_ s: String, _ n: Int) -> String { s + String(repeating: " ", count: max(0, n - s.count)) }

  static func claude(_ cols: Int) -> String {
    let w = max(30, cols), line = String(repeating: "─", count: w)
    let orange = "215;119;87", green = "78;186;101", grey = "153;153;153", red = "255;107;128"
    var s = "\(e)[?25h\(e)[?2004h\(e)]0;✳ Rechnung prüfen\u{7}"
    s += c(orange, " ▐\(e)[48;2;0;0;0m▛███▜\(e)[49m▌") + "   \(e)[1mClaude Code\(e)[22m " + c(grey, "v2.1.4") + "\r\n"
    s += c(orange, "▝▜\(e)[48;2;0;0;0m█████\(e)[49m▛▘") + "  " + c(grey, "Opus 5.6 · Claude Max") + "\r\n"
    s += c(orange, "  ▘▘ ▝▝  ") + "  " + c(grey, "~/projekte/rechnungen") + "\r\n\r\n"
    s += "\(e)[48;2;55;55;55m" + pad("> Warum fehlt auf der Rechnung die Umsatzsteuer?", w) + "\(e)[49m\r\n\r\n"
    s += "⏺ Ich sehe mir die Berechnung an.\r\n\r\n"
    s += c(green, "⏺") + " \(e)[1mRead\(e)[22m(src/rechnung/summe.ts)\r\n  ⎿  Read \(e)[1m84\(e)[22m lines\r\n\r\n"
    s += c(green, "⏺") + " \(e)[1mUpdate\(e)[22m(src/rechnung/summe.ts)\r\n  ⎿  Added \(e)[1m2\(e)[22m lines, removed \(e)[1m1\(e)[22m line\r\n"
    s += "      " + c(grey, "41") + "   const netto = posten.reduce(summe, 0);\r\n"
    s += "      \(e)[48;2;122;41;54m" + pad("42 -   return netto;", w - 6) + "\(e)[49m\r\n"
    s += "      \(e)[48;2;34;92;43m" + pad("42 +   const steuer = runde(netto * satz);", w - 6) + "\(e)[49m\r\n"
    s += "      \(e)[48;2;34;92;43m" + pad("43 +   return netto + steuer;", w - 6) + "\(e)[49m\r\n\r\n"
    s += c(red, "⏺") + " \(e)[1mBash\(e)[22m(npm test)\r\n  ⎿  " + c(red, "Error: 1 von 12 Prüfungen fehlgeschlagen") + "\r\n     … +7 lines " + c(grey, "(ctrl+o to expand)") + "\r\n\r\n"
    s += "⏺ Die Steuer fehlte in \(e)[38;5;153msumme.ts\(e)[39m. Der \(e)[1mkleine Satz\(e)[22m ist noch \(e)[3mnicht\(e)[23m abgedeckt:\r\n\r\n"
    s += "  ┌──────────┬───────┬─────────┐\r\n  │ Satz     │ alt   │ neu     │\r\n  ├──────────┼───────┼─────────┤\r\n  │ 20 %     │ 100 € │ 120 €   │\r\n  │ 10 %     │ 100 € │ 110 €   │\r\n  └──────────┴───────┴─────────┘\r\n\r\n"
    s += c(orange, "✻") + " " + c(orange, "Rechne nach…") + " " + c(grey, "(12s · ↓ 1.2k tokens · esc to interrupt)") + "\r\n\r\n"
    s += c("136;136;136", line) + "\r\n> \r\n" + c("136;136;136", line) + "\r\n  " + c("175;135;255", "⏵⏵ accept edits on") + c(grey, " (shift+tab to cycle)") + "\(e)[2A\r\(e)[2C"
    return s
  }
  static func approval(_ cols: Int) -> String {
    let b = "177;185;249", w = max(30, cols)
    return "\r\(e)[1A\(e)[J" + c(b, String(repeating: "─", count: w)) + "\r\n \(e)[1m" + c(b, "Bash command") + "\(e)[22m\r\n\r\n   npm run build\r\n   \(e)[2mBaut die Rechnung neu\(e)[22m\r\n\r\n Do you want to proceed?\r\n " + c(b, "❯ 1. Yes") + "\r\n   2. Yes, and don't ask again for npm run\r\n   3. No, and tell Claude what to do\r\n\r\n \(e)[2mEsc to cancel · Tab to amend\(e)[22m\(e)[?25l"
  }
  static var glyphs: String {
    var s = "Kästchen\r\n┌─┬─┐ ╔═╦═╗ ┏━┳━┓ ╭─┬─╮ ╒═╤═╕ ╓─╥─╖\r\n│ │ │ ║ ║ ║ ┃ ┃ ┃ │ │ │ │ │ │ ║ ║ ║\r\n├─┼─┤ ╠═╬═╣ ┣━╋━┫ ├─┼─┤ ╞═╪═╡ ╟─╫─╢\r\n└─┴─┘ ╚═╩═╝ ┗━┻━┛ ╰─┴─╯ ╘═╧═╛ ╙─╨─╜\r\n"
    s += "┄┅┆┇┈┉┊┋╌╍╎╏╱╲╳ ┝┞┟┠┡┢ ╴╵╶╷╸╹╺╻╼╽╾╿\r\n"
    s += "Blöcke ▁▂▃▄▅▆▇█▉▊▋▌▍▎▏▐▔▕ ░▒▓ ▖▗▘▙▚▛▜▝▞▟\r\n██████▌ ▐█████\r\n██████▌ ▐█████\r\n"
    s += "Powerline \(e)[44m a \(e)[34;42m\u{E0B0}\(e)[30m b \(e)[32;49m\u{E0B0}\(e)[0m \u{E0B2}\u{E0B1}\u{E0B3}\u{E0B4}\u{E0B6}\r\n"
    s += "Zeichen ✳✢✶✻✽·●○◐◑◒◓◉⏺⏵⏸⏹☐☒☑✔✗✘✕✖\r\n        ⎿ x ↳↵⇧⌘⌥⌃⎋⌫⇥⎇⚠ℹ⧉★☆♡⚙⚑⚐⋮⋯➜➤❯❮›‹\r\n"
    s += "        ←↑→↓↔↕⇐⇒ ▲▶▼◀△▷▽◁■□▪▫◆◇ ⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏\r\n"
    s += "VS16    |⏺️|✳️|⚠️|❤️|✔️|ℹ️|\r\n"
    s += "Emoji   |😀|🚀|✅|❌|⭐|🎉|👍🏽|🇦🇹|👨‍👩‍👧|\r\nneu     |🪛|🫠|🪿|🛝|\r\n"
    s += "Schrift |äöüß|éèñ|e\u{301}|Ωλ|Жи|漢字|かな|한글|ｆｕ|ไทย|\r\n"
    s += "        |שלום|سلام|हिन्दी|\r\n"
    return s
  }
  static var colors: String {
    var s = ""
    for i in 0..<16 { s += "\(e)[48;5;\(i)m   " + (i == 7 ? "\(e)[0m\r\n" : "") }
    s += "\(e)[0m\r\n"
    for i in 0..<16 { s += "\(e)[38;5;\(i)m Aa" + (i == 7 ? "\(e)[0m\r\n" : "") }
    s += "\(e)[0m\r\n"
    for r in 0..<6 { for i in 0..<36 { s += "\(e)[48;5;\(16 + r * 36 + i)m " }; s += "\(e)[0m\r\n" }
    for i in 0..<24 { s += "\(e)[48;5;\(232 + i)m  "; if i == 11 { s += "\(e)[0m\r\n" } }
    s += "\(e)[0m\r\n"
    for i in 0..<44 { s += "\(e)[48;2;\(255 - i * 5);\(i * 5);128m " }
    s += "\(e)[0m\r\n\r\n\(e)[1mfett\(e)[0m \(e)[2mmatt\(e)[0m \(e)[3mkursiv\(e)[0m \(e)[1;3mbeides\(e)[0m \(e)[7minvers\(e)[0m \(e)[9mdurch\(e)[0m \(e)[53müber\(e)[0m\r\n"
    s += "\(e)[4meinfach\(e)[0m \(e)[4:2mdoppelt\(e)[0m \(e)[4:3;58;2;255;100;100mgewellt\(e)[0m \(e)[4:4mpunkte\(e)[0m \(e)[4:5mstriche\(e)[0m\r\n"
    s += "\(e)[1;31mfett rot\(e)[0m \(e)[31mrot\(e)[0m \(e)[30;40mschwarz auf schwarz\(e)[0m\r\n\(e)[38;2;40;50;45mfast wie der Grund\(e)[0m \(e)[44;33mgelb auf blau\(e)[0m\r\n\(e)[8mversteckt\(e)[0m| \(e)[48;2;250;240;200;38;2;240;230;190mhell auf hell\(e)[0m\r\n"
    return s
  }
  static var links: String {
    "Adresse im Text: https://example.com/werkbank/anleitung\r\n\r\nBenannt: \(e)]8;;https://example.com/a\u{7}Zur Anleitung\(e)]8;;\u{7} und weiter\r\n\r\nLang: https://example.com/ein/sehr/langer/pfad/der/ueber/den/rand/laeuft/und/weiter?q=1.\r\n\r\nEnde\r\n$ "
  }
  static func fullscreen(_ cols: Int, _ rows: Int) -> String {
    var s = "\(e)[?1049h\(e)[?1000h\(e)[?1002h\(e)[?1006h\(e)[2J\(e)[H\(e)[7m" + pad(" Vollbild mit Maus", cols) + "\(e)[0m"
    for i in 2..<max(3, rows) { s += "\(e)[\(i);1H Zeile \(i)" }
    return s
  }
  static let long: String = {
    var s = ""
    for i in 1...13000 { s += i % 7 == 0 ? "\(e)[32m⏺\(e)[0m \(e)[1mSchritt \(i)\(e)[0m mit Umlauten äöü und │ Strich\r\n" : i % 11 == 0 ? "  ⎿  \(e)[38;5;\(i % 200 + 20)mfarbige Zeile \(i)\(e)[0m ✻ 漢字\r\n" : "Zeile \(i) gewöhnlicher Text, wie er oft vorkommt\r\n" }
    return s + "$ "
  }()
  static let flood: String = { var s = ""; for i in 0..<400 { s += "\(e)[3\(i % 8)mAusgabe \(i)\(e)[0m und noch etwas Text dahinter, damit die Zeile voll wird ⏺ │\r\n" }; return s }()
}
