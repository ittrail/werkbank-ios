import Foundation

/// Zeit je Datei: im Ganzen und das längste Stück (so lange steht im schlimmsten Fall die Oberfläche), danach das Lesen
enum Tempo {
  static func ms(_ f: () -> Void) -> Double { let t = DispatchTime.now().uptimeNanoseconds; f(); return Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6 }
  static func memory() -> Int { var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / 4); _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }; return Int(i.phys_footprint) >> 20 }
  /// Wie in der App: Der Kern füttert im eigenen Faden, dieser hier liest alle 8 ms einen Schirm. Gemessen wird, wie lange er dabei wartet.
  static func engine(_ files: [String]) {
    for f in files {
      let d = try! Data(contentsOf: URL(fileURLWithPath: f)), e = Engine(cols: 60, rows: 40) {}
      e.caughtUp(); let start = DispatchTime.now().uptimeNanoseconds, done = DispatchSemaphore(value: 0)
      var i = 0; while i < d.count { e.data(d.subdata(in: i..<min(i + 65536, d.count))); i += 65536 }
      Thread.detachNewThread { e.drain(); done.signal() }
      var waits: [Double] = []
      while done.wait(timeout: .now() + .milliseconds(8)) == .timedOut { waits.append(ms { _ = e.show { t in for k in max(0, t.lineCount - 40)..<t.lineCount { _ = t.line(k)!.copy() } } }) }
      waits.sort(); let all = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
      print((f as NSString).lastPathComponent, String(format: "%.0f ms im Ganzen, %d Bilder dabei, längstes Warten auf ein Bild %.1f ms", all, waits.count, waits.last ?? 0)); fflush(stdout)
    }
  }
  static func run(_ files: [String]) {
    let env = ProcessInfo.processInfo.environment, slice = Int(env["STUECK"] ?? "16384")!, cols = Int(env["COLS"] ?? "120")!, rows = Int(env["ROWS"] ?? "50")!
    for f in files {
      let b = [UInt8](try! Data(contentsOf: URL(fileURLWithPath: f))), t = Emulator(cols: cols, rows: rows, history: 12000), before = memory()
      var most = 0.0, replies = 0; t.windows = true; t.answer = { replies += $0.utf8.count }
      let all = ms { b.withUnsafeBufferPointer { p in var i = 0; while i < p.count { let n = min(slice, p.count - i); most = max(most, ms { t.feed(UnsafeBufferPointer(rebasing: p[i..<(i + n)])) }); i += n } } }
      let mem = memory() - before, last = t.lastRow
      func far(_ x: String) -> Double { var from: Int? = 0, worst = 0.0; while let a = from { worst = max(worst, ms { from = t.find(x, from: a, lines: 400).next }) }; return worst }
      let r: [(String, Double)] = [("verweise", ms { _ = t.links(last - 2) }), ("wort", ms { _ = t.word(Spot(row: last - 2, col: 5)) }), ("zeile", ms { _ = t.wholeLine(last - 2).map { t.text($0) } }), ("alles", ms { _ = t.everything.map { t.text($0) } }), ("suche", far("zzz")), ("breiter", ms { t.resize(cols + 1, rows) }), ("schmal", ms { t.resize(40, rows) })]
      let name = ((f as NSString).lastPathComponent as NSString).deletingPathExtension
      print(name.padding(toLength: 16, withPad: " ", startingAt: 0), String(format: "%6.0f ms, längstes Stück %7.1f ms, %4d MB, Antwort %d Zeichen,", all, most, mem, replies), r.map { $0.0 + String(format: " %.1f", $0.1) }.joined(separator: ", "))
      fflush(stdout)
    }
  }
}
