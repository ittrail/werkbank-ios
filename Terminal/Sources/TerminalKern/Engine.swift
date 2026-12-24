import Foundation
import Synchronization
import os

/// Hält ein Terminal und füttert es im eigenen Faden, damit auch 5 MB am Stück die Oberfläche nicht anhalten. Alles, was der
/// Rechner schickt, wirkt der Reihe nach; was die Oberfläche wissen muss, sammelt sich und kommt gebündelt mit `take`.
public final class Engine: @unchecked Sendable {
  public struct News: Sendable {
    /// Antworten des Terminals, die ans Programm gehen
    public var answers = ""
    /// Größe, die gemeldet werden soll
    public var wish: SizeRule.Size?
    public var by = "", title = "", hasContent = false, exit: Int32?
    /// Es wird noch nachgereicht: Was zu sehen ist, ist alt
    public var stale = false
    /// So oft war schon alles nachgereicht. In einer schnellen Leitung ist es vorbei, bevor jemand `stale` gesehen hat.
    public var turns = 0
  }

  private let queue = DispatchQueue(label: "at.ittrail.werkbank.terminal", qos: .userInitiated)
  private let lock = OSAllocatedUnfairLock()
  /// Wer lesen will. Die Sperre ist nicht gerecht: Ohne diesen Zähler käme die Oberfläche bei viel Ausgabe nie dran.
  private let readers = Atomic<Int>(0)
  private let onNews: @Sendable () -> Void

  // Unter der Sperre
  private let terminal: Emulator
  private var rule = SizeRule(), news = News(), told = false
  /// Es kommt noch Nachgereichtes: nichts beantworten, nichts zeigen
  private var replay = false, mayAnswer = true
  /// Bildschirm, für den `hasContent` gilt
  private var seen = 0
  private var syncSince: ContinuousClock.Instant?

  /// `onNews` kommt aus einem beliebigen Faden und erst dann wieder, wenn `take` geholt hat
  public init(cols: Int = 80, rows: Int = 24, history: Int = 12000, onNews: @escaping @Sendable () -> Void) {
    terminal = Emulator(cols: cols, rows: rows, history: history); self.onNews = onNews
    terminal.answer = { [unowned self] s in if !replay, mayAnswer, rule.by == nil { news.answers += s } }
  }

  // MARK: Vom Rechner

  /// Bildschirm leeren. Bis `caughtUp` kommt der bisherige Inhalt; so lange bleibt stehen, was die Ansicht zuletzt gezeigt hat.
  public func reset() {
    queue.async { [self] in
      locked {
        terminal.reset(); terminal.title = ""; terminal.epoch += 1
        replay = true; news.stale = true; news.exit = nil; syncSince = nil
      }
      tell()
    }
  }
  /// Was dasteht, bleibt zu lesen, kann bis zu `caughtUp` aber alt sein
  public func outdated() { queue.async { [self] in locked { news.stale = true }; tell() } }
  /// Statt `reset`: Der Bildschirm stimmt noch, es folgt nur Verpasstes
  public func resumed() { queue.async { [self] in locked { replay = true; news.stale = true }; tell() } }
  /// Ab jetzt geschieht, was kommt. Fragen des Programms davor sind längst beantwortet.
  public func caughtUp() { queue.async { [self] in locked { replay = false; news.stale = false; news.turns += 1; look() }; tell() } }
  public func data(_ d: Data) {
    queue.async { [self] in
      d.withUnsafeBytes { raw in
        let all = raw.bindMemory(to: UInt8.self)
        var i = 0
        while i < all.count {
          // Kleine Stücke: So lange wartet die Anzeige höchstens auf das Schloss
          let n = min(4096, all.count - i)
          var spins = 0
          while readers.load(ordering: .relaxed) > 0, spins < 200 { usleep(50); spins += 1 }
          locked {
            terminal.feed(UnsafeBufferPointer(rebasing: all[i..<(i + n)]))
            if !terminal.modes.sync { syncSince = nil } else if syncSince == nil { syncSince = .now }
          }
          i += n
        }
      }
      if locked({ if !replay { look() }; return !replay }) { tell() }
    }
  }
  public func size(_ s: SizeRule.Size, mine: Bool, by: String) {
    queue.async { [self] in
      locked { apply(rule.size(s, mine: mine, by: by.isEmpty ? "?" : by)) }
      tell()
    }
  }
  public func ended(_ code: Int32) {
    queue.async { [self] in locked { news.exit = code; news.stale = false; if replay { replay = false; look() } }; tell() }
  }

  private func look() {
    news.title = terminal.title
    if !news.hasContent || terminal.epoch != seen { news.hasContent = terminal.hasText(24); seen = terminal.epoch }
  }

  // MARK: Von der Oberfläche

  /// So viele Zeichen passen in die Ansicht
  public func fits(_ s: SizeRule.Size) {
    locked { apply(rule.fits(s)) }
    tell()
  }
  /// Nur wer hier arbeiten darf, antwortet dem Programm
  public func mayAnswer(_ on: Bool) { locked { mayAnswer = on } }
  public func theme(_ t: Theme) { locked { terminal.theme = t } }
  public func windows(_ on: Bool) { locked { terminal.windows = on } }
  public func take() -> News {
    locked {
      let n = news
      news.answers = ""; news.wish = nil; told = false
      return n
    }
  }
  /// Zugriff auf das Terminal. Kurz halten: So lange steht die Ausgabe.
  public func read<T>(_ f: (Emulator) -> T) -> T { locked { f(terminal) } }
  /// Dasselbe zum Zeichnen; entfällt, solange der Bildschirm nur halb nachgereicht ist
  public func show(_ f: (Emulator) -> Void) -> Bool { locked { if !replay { f(terminal) }; return !replay } }
  /// Sucht im ganzen Verlauf, in Scheiben, zwischen denen Ausgabe und Bild drankommen. `nil`, wenn abgebrochen wurde
  public func find(_ term: String, most: Int = 20000) -> [Span]? {
    var res: [Span] = [], from: Int? = 0
    while let row = from, res.count < most {
      if Task.isCancelled { return nil }
      let (found, next) = locked { terminal.find(term, from: row, lines: 400, most: most - res.count) }
      res += found; from = next
    }
    return res
  }
  /// Mitten in einer zusammengehörigen Ausgabe (DEC 2026) wird nicht gezeichnet. Vergisst das Programm das Ende, gilt es nach einer Sekunde.
  public var settled: Bool { locked { !replay && syncSince.map { ContinuousClock.now - $0 > .seconds(1) } ?? true } }

  /// Wartet, bis alles bisher Geschickte verarbeitet ist; für Prüfungen
  public func drain() { queue.sync {} }

  private func apply(_ s: SizeRule.Step) {
    if let a = s.apply { terminal.resize(a.cols, a.rows) }
    if let t = s.tell { news.wish = t }
    news.by = rule.by ?? ""
  }
  private func locked<T>(_ f: () -> T) -> T {
    readers.add(1, ordering: .relaxed)
    defer { readers.subtract(1, ordering: .relaxed) }
    return lock.withLockUnchecked(f)
  }
  private func tell() {
    if locked({ let first = !told; told = true; return first }) { onNews() }
  }
}

extension Emulator {
  /// Stehen mehr als `n` sichtbare Zeichen da?
  func hasText(_ n: Int) -> Bool {
    var seen = 0
    for i in 0..<lineCount {
      guard let l = line(i) else { continue }
      for x in 0..<l.trimmedLength where l[x].hasContent && l[x].code != 0x20 { seen += 1; if seen > n { return true } }
    }
    return false
  }
}
