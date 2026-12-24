import CryptoKit
import Foundation

/// Prüflauf für den Kern: nimmt Fälle (Aufbau in format.mjs) und schreibt auf, was danach in jeder Zelle steht, in derselben Form wie ref.mjs.
///   lauf datei <Datei.fall>   schreibt daneben .sw mit einer Prüfsumme je Bild. Stürzt ein Fall ab, geht es mit dem nächsten weiter.
///   lauf teil <Datei.fall> <erster Fall>   dasselbe im selben Prozess, für `datei`
///   lauf rede                 Fälle über stdin, Bilder über stdout, zum Einkreisen
@main enum Lauf {
  static let base = Theme.table(Theme.desktop.ansi) + [Theme.desktop.foreground, Theme.desktop.background, Theme.desktop.cursor]

  static func run(_ b: [UInt8]) -> [String] {
    func u16(_ i: Int) -> Int { Int(b[i]) | Int(b[i + 1]) << 8 }
    func u32(_ i: Int) -> Int { u16(i) | u16(i + 2) << 16 }
    let t = Emulator(cols: u16(0), rows: u16(2), history: u32(4)); t.windows = b[8] == 1
    var out: [String] = [], replies = "", i = 12
    t.answer = { replies += $0 }
    while i < b.count {
      switch b[i] {
      case 2: out.append(dump(t, replies))
      case 1: t.resize(u16(i + 1), u16(i + 3))
      default:
        let n = u32(i + 1)
        // Eigene Kopie am Ende einer Speicherseite wäre genauer; der Adressprüfer sieht Fehler auch so
        Array(b[(i + 5)..<(i + 5 + n)]).withUnsafeBufferPointer { t.feed($0) }
        i += n
      }
      i += 5
    }
    out.append(dump(t, replies))
    reads(t)
    return out
  }
  /// Liest so, wie Ansicht, Auswahl, Suche und Vorlesen es tun. Hier zählt nur, dass nichts abstürzt oder hängt.
  static func reads(_ t: Emulator) {
    _ = t.everything.map { t.text($0) }
    for row in Set([t.firstRow, t.firstRow + t.base, t.firstRow + t.base + t.cursor.y, t.lastRow]) {
      _ = t.wholeLine(row).map { t.text($0) }
      for col in Set([0, 1, t.cols / 2, t.cols - 1]) { _ = t.word(Spot(row: row, col: col)).map { t.text($0) }; _ = t.link(Spot(row: row, col: col)) }
    }
    for q in ["a", "日", "e\u{301}", " "] { var from: Int? = t.firstRow; while let f = from { let r = t.find(q, from: f, lines: 400, most: 500); for s in r.found { _ = t.text(s) }; from = r.next } }
    for i in 0..<t.lineCount { _ = t.line(i)!.copy() }
    _ = t.hasText(24)
  }

  static func bit(_ v: Bool) -> Int { v ? 1 : 0 }
  static func hex(_ v: UInt32) -> String { String(v, radix: 16) }
  static func cut(_ s: String, _ n: Int) -> String { s.unicodeScalars.count <= n ? s : String(String.UnicodeScalarView(s.unicodeScalars.prefix(n))) }
  /// Ob die Schreibmarke blinkt, ist getrennt geprüft
  static func plain(_ s: String) -> String { s.contains("[?12;") || s.contains("P1$r") ? s.replacingOccurrences(of: "\u{1B}\\[\\?12;\\d\\$y|\u{1B}P1\\$r\\d q\u{1B}\\\\", with: "", options: .regularExpression) : s }

  static func dump(_ t: Emulator, _ replies: String) -> String {
    let m = t.modes, mouse = ["NONE", "X10", "VT200", "DRAG", "ANY"][Int(t.mouse.rawValue)], encoding = ["DEFAULT", "SGR", "SGR_PIXELS"][Int(t.encoding.rawValue)]
    var s = "groesse \(t.cols)x\(t.rows) marke \(t.buf.x),\(t.buf.y) alt \(bit(t.isAlt))\n"
    s += "schalter versteckt\(bit(t.cursorHidden)) app\(bit(m.appCursor)) block\(bit(m.appKeypad)) klammer\(bit(m.bracketedPaste)) fokus\(bit(m.focus)) sync\(bit(m.sync)) maus \(mouse) \(encoding) form \(["block", "underline", "bar"][Int(t.cursorShape.rawValue)])\n"
    s += "titel \(json(cut(t.title, 200)))\nfarben"
    for (k, v) in t.colors.sorted(by: { $0.key < $1.key }) where v != base[k] { s += " \(k)=\(hex(v))" }
    s += "\nantworten \(json(plain(replies)))\n"
    for (name, b) in [("normal", t.normal), ("alt", t.alt)] {
      s += "\(name) \(b.lines.count) ab \(b.base) bereich \(b.scrollTop)-\(b.scrollBottom)\n"
      for y in 0..<b.lines.count { if let l = b.lines[y] { line(&s, l, t.cols) } else { s += "FEHLT" }; s += "\n" }
    }
    return s
  }
  static func line(_ s: inout String, _ l: Line, _ cols: Int) {
    var r = l.isWrapped ? ">" : "|", last = "0,0", gap = 0
    for x in 0..<cols {
      let c = l[x], e = c.bg & Cell.extended != 0 ? l.ext[x] : nil
      let u = e.map { $0.raw >> 26 & 7 } ?? 0
      let attr = "\(hex(c.fg)),\(hex(c.bg & ~Cell.extended))" + (u != 0 ? ",\(u):\(hex(shade(e!.color)))" : "") + (e?.link.map { "," + cut($0.uri, 60) } ?? "")
      if attr != last { r += String(repeating: "␣", count: gap) + "{\(attr)}"; gap = 0; last = attr }
      if c.width == 0, !c.hasContent { continue }
      let text = cut(l.text(x), 20)
      if text.isEmpty, c.width == 1 { gap += 1; continue }
      r += String(repeating: "␣", count: gap) + (text.isEmpty ? "␣" : text) + (c.width == 1 ? "" : "^\(c.width)"); gap = 0
    }
    s += r
  }
  static func shade(_ c: UInt32) -> UInt32 { c & 0x300_0000 == 0 || c == 0x3FF_FFFF ? 0 : c & 0x300_0000 == 0x300_0000 ? c : c & 0x300_00FF }
  /// Wie JSON.stringify
  static func json(_ s: String) -> String {
    var r = "\""
    for u in s.unicodeScalars {
      switch u.value {
      case 0x22, 0x5C: r += "\\"; r.unicodeScalars.append(u)
      case 8: r += "\\b"
      case 9: r += "\\t"
      case 10: r += "\\n"
      case 12: r += "\\f"
      case 13: r += "\\r"
      case 0..<32: r += String(format: "\\u%04x", u.value)
      default: r.unicodeScalars.append(u)
      }
    }
    return r + "\""
  }
  static func sum(_ s: String) -> String { Insecure.MD5.hash(data: Data(s.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined() }

  static func main() {
    let args = CommandLine.arguments
    // Ein Absturz soll nur eine Zeile kosten, keinen Bericht des Systems
    if ProcessInfo.processInfo.environment["LAUF_OFFEN"] == nil { for s in [SIGTRAP, SIGSEGV, SIGBUS, SIGILL, SIGABRT, SIGALRM] { signal(s) { _exit(100 + $0) } } }
    switch args.count > 1 ? args[1] : "" {
    case "rede":
      func read(_ n: Int) -> [UInt8]? { var d = [UInt8](repeating: 0, count: n), at = 0; while at < n { let k = d.withUnsafeMutableBytes { Darwin.read(0, $0.baseAddress! + at, n - at) }; if k <= 0 { return nil }; at += k }; return d }
      while let h = read(4), let b = read(Int(h[0]) | Int(h[1]) << 8 | Int(h[2]) << 16 | Int(h[3]) << 24) {
        // Je Fall ein eigener Prozess, sonst wäre nach dem ersten Absturz Schluss
        var ends: [Int32] = [0, 0]; pipe(&ends)
        let p = Process(), feed = Pipe(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: args[0]); p.arguments = ["einer"]; p.standardInput = feed; p.standardOutput = out
        try! p.run(); feed.fileHandleForWriting.write(Data(b)); try! feed.fileHandleForWriting.close()
        var d = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit(); close(ends[0]); close(ends[1])
        if p.terminationStatus != 0 { d += Data((d.isEmpty ? "" : "\u{1}").utf8) + Data("ABSTURZ Signal \(p.terminationStatus - 100)".utf8) }
        let n = UInt32(d.count); FileHandle.standardOutput.write(Data([UInt8(n & 255), UInt8(n >> 8 & 255), UInt8(n >> 16 & 255), UInt8(n >> 24)]) + d)
      }
    case "einer":
      alarm(20)
      FileHandle.standardOutput.write(Data(run([UInt8](FileHandle.standardInput.readDataToEndOfFile())).joined(separator: "\u{1}").utf8))
    case "teil":
      let all = [UInt8](try! Data(contentsOf: URL(fileURLWithPath: args[2]))), first = Int(args[3])!
      let out = FileHandle(forWritingAtPath: String(args[2].dropLast(5)) + ".sw")!; out.seekToEndOfFile()
      var i = 0, k = 0
      while i < all.count {
        let n = Int(all[i]) | Int(all[i + 1]) << 8 | Int(all[i + 2]) << 16 | Int(all[i + 3]) << 24
        if k >= first { alarm(20); autoreleasepool { out.write(Data((run(Array(all[(i + 4)..<(i + 4 + n)])).map(sum).joined(separator: " ") + "\n").utf8)) } }
        i += 4 + n; k += 1
      }
    case "datei":
      for name in args.dropFirst(2) {
        let out = String(name.dropLast(5)) + ".sw"; FileManager.default.createFile(atPath: out, contents: nil)
        var next = 0
        while true {
          let p = Process(); p.executableURL = URL(fileURLWithPath: args[0]); p.arguments = ["teil", name, "\(next)"]
          try! p.run(); p.waitUntilExit()
          if p.terminationStatus == 0 { break }
          let s = p.terminationStatus - 100, h = FileHandle(forWritingAtPath: out)!; h.seekToEndOfFile(); h.write(Data((s == SIGALRM ? "HAENGT\n" : "ABSTURZ_Signal_\(s)\n").utf8)); try! h.close()
          next = try! String(contentsOfFile: out, encoding: .utf8).split(separator: "\n").count
        }
      }
    case "tasten": Tasten.write(args[2])
    case "tempo": Tempo.run(Array(args.dropFirst(2)))
    case "faden": Tempo.engine(Array(args.dropFirst(2)))
    default: print("lauf datei|rede|tasten|tempo|faden")
    }
  }
}
