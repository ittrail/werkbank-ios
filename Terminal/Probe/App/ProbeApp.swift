import SwiftUI
import UIKit
import WerkbankTerminal

/// Startet mit `-szene <name>`; siehe `Scene`. Weitere Schalter: `-sprache en`, `-thema nacht`, `-schrift 17`, `-rechner linux`, `-geruest app`, `-sperre 1`.
@main struct ProbeApp: App {
  @State private var pc = FakePC(Setup())
  var body: some Scene {
    WindowGroup {
      ZStack(alignment: .topLeading) {
        if pc.setup.framed { Frame { TerminalScreen(model: pc.model) } } else { TerminalScreen(model: pc.model) }
        // Für die Prüfungen: was beim Rechner ankam und wie groß er das Terminal glaubt
        VStack { Text(pc.log).accessibilityIdentifier("probe.log"); Text(pc.size).accessibilityIdentifier("probe.size"); Text(pc.note).accessibilityIdentifier("probe.note") }
          .font(.system(size: 4)).foregroundStyle(.clear).frame(width: 60, height: 12).allowsHitTesting(false)
      }
      .background(Color(red: 0x14 / 255, green: 0x1B / 255, blue: 0x17 / 255), ignoresSafeAreaEdges: .all)
      .preferredColorScheme(pc.setup.dark)
    }
  }
}

struct Setup {
  let scene: String, language: String?, font: Double, dark: ColorScheme?, windows: Bool, framed: Bool
  init() {
    let d = UserDefaults.standard
    scene = d.string(forKey: "szene") ?? "claude"; language = d.string(forKey: "sprache")
    font = d.double(forKey: "schrift") > 0 ? d.double(forKey: "schrift") : 13
    windows = d.string(forKey: "rechner") != "linux"; framed = d.string(forKey: "geruest") == "app"
    dark = switch d.string(forKey: "thema") { case "nacht": .dark; case "tag": .light; default: nil }
  }
}

/// Aufbau wie in der App: Reiter, darin ein Weg mit eigenem Kopf, das Terminal zwei Ebenen tief. Was die Tastatur verdeckt, erfährt eine Ansicht dort anders als ganz oben.
private struct Frame<Content: View>: View {
  @ViewBuilder let content: Content
  @State private var tab = 0
  @State private var path = [1]
  @State private var typing = false
  var body: some View {
    TabView(selection: $tab) {
      ForEach(0..<3) { n in
        NavigationStack(path: n == 0 ? $path : .constant([])) {
          VStack(spacing: 0) { Color.clear.frame(maxHeight: .infinity); if !typing { Text(verbatim: "Fuß").frame(height: 56) } }
            .toolbarVisibility(.hidden, for: .navigationBar)
            .navigationDestination(for: Int.self) { _ in
              VStack(spacing: 0) {
                Text(verbatim: "Kopf").frame(maxWidth: .infinity, minHeight: 52)
                ZStack { Color.clear; VStack(spacing: 0) { content; EmptyView() } }
              }
              .toolbarVisibility(.hidden, for: .navigationBar)
            }
        }
        .toolbarVisibility(.hidden, for: .tabBar).tag(n)
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in typing = true }
    .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in typing = false }
  }
}

/// Spielt den Rechner am anderen Ende: gibt vorbereitete Ausgabe und schreibt mit, was ankommt. Tippen zeigt er wie eine Shell.
@MainActor @Observable final class FakePC: TerminalOutput {
  let model: TerminalModel, setup: Setup
  private(set) var log = ""
  private(set) var size = ""
  private(set) var note = ""
  @ObservationIgnored private var begun = false
  @ObservationIgnored private var foreign = false
  @ObservationIgnored private var cols = 80
  @ObservationIgnored private var rows = 24
  @ObservationIgnored private var meter: Meter?

  init(_ s: Setup) {
    setup = s; model = TerminalModel(fontSize: s.font)
    model.output = self; model.language = s.language; model.windows = s.windows
  }
  /// Erst wenn die Ansicht ihre Größe gemeldet hat, wie bei einem echten Programm
  private func begin() {
    if begun { return }
    begun = true
    switch setup.scene {
    case "fremd": foreign = true; model.size(cols: 120, rows: 40, mine: false, by: "Büro-PC"); feed(Samples.claude(118))
    case "ansehen": model.canWork = false; feed(Samples.claude(cols))
    case "fremdansehen": foreign = true; model.canWork = false; model.size(cols: 120, rows: 40, mine: false, by: "Büro-PC"); feed(Samples.claude(118))
    case "freigabe": feed(Samples.claude(cols) + Samples.approval(cols)); model.awaitsApproval = true
    case "zeichen": feed(Samples.glyphs)
    case "farben": feed(Samples.colors)
    case "links": feed(Samples.links)
    case "schirm": feed(Samples.fullscreen(cols, rows))
    case "lang": feed(Samples.long)
    case "suche": feed(Samples.long); model.openFind()
    case "flut": feed(Samples.long); measure(flood: true)
    case "rollen": feed(Samples.long); measure(flood: false)
    default: feed(Samples.claude(cols))
    }
    // Die Sperre der App legt kurz ein eigenes Fenster darüber
    if UserDefaults.standard.bool(forKey: "sperre"), let s = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
      let w = UIWindow(windowScene: s); w.windowLevel = .alert + 1; w.rootViewController = UIHostingController(rootView: Color.brown); w.isHidden = false
      Task { try? await Task.sleep(for: .seconds(1)); w.isHidden = true }
    }
    // Für Aufnahmen der Bewegung
    if UserDefaults.standard.bool(forKey: "tastatur") {
      Task { for i in 0..<4 { try? await Task.sleep(for: .seconds(1.5)); if i % 2 == 0 { model.focus() } else { model.blur() } } }
    }
  }
  private func feed(_ s: String) { model.reset(); model.data(Data(s.utf8)); model.caughtUp() }

  /// Misst, wie lange der Hauptfaden je Bild braucht
  private func measure(flood: Bool) {
    Task {
      try? await Task.sleep(for: .seconds(1.5))
      guard let scroll = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first.flatMap(Meter.scroller) else { note = "kein Terminal gefunden"; return }
      let m = Meter(scroll, flood: flood) { [self] in note = $0; NSLog("MESSUNG %@", $0) }
      meter = m
      if flood {
        let chunk = Data(Samples.flood.utf8), n = 5_000_000 / chunk.count, model = model
        let start = Date.now
        await Task.detached { for _ in 0..<n { model.data(chunk) } }.value
        m.fed(start)
      }
      m.start()
    }
  }

  /// So lange braucht eine Antwort hin und zurück; für die Prüfungen mit `-verzug`
  func answer(_ text: String) async -> Bool {
    let lag = UserDefaults.standard.double(forKey: "verzug"); try? await Task.sleep(for: .seconds(lag / 2)); write(text)
    if setup.scene == "freigabe" { model.data(Data(Samples.approval(cols).replacingOccurrences(of: "npm run build", with: "npm run deploy").utf8)) }
    try? await Task.sleep(for: .seconds(lag / 2)); return true
  }
  func write(_ text: String) {
    log = String((log + FakePC.shown(text)).suffix(400))
    if foreign { foreign = false; model.size(cols: cols, rows: rows, mine: true, by: "") }
    if setup.scene == "schirm" { model.data(Data("\u{1b}[\(rows);1H\u{1b}[2K\u{1b}[7m \(FakePC.shown(text).suffix(cols - 4)) \u{1b}[0m".utf8)); return }
    var out = ""
    for c in text.unicodeScalars {
      switch c.value {
      case 0x7F: out += "\u{8} \u{8}"
      case 0x0D: out += "\r\n"
      case 0x20...: out.unicodeScalars.append(c)
      default: break
      }
    }
    if !text.hasPrefix("\u{1b}") { model.data(Data(out.utf8)) }
  }
  func paste(_ text: String, bracketed: Bool) { write(bracketed ? "\u{1b}[200~\(text)\u{1b}[201~" : text) }
  func resize(cols: Int, rows: Int) {
    self.cols = cols; self.rows = rows; size += "\(cols)x\(rows) "
    if !foreign { model.size(cols: cols, rows: rows, mine: true, by: "") }
    begin()
  }
  func takeSize() { log += "<nimmt>"; foreign = false; model.size(cols: cols, rows: rows, mine: true, by: "") }
  func open(link: String) { log += "<link \(link)>" }
  func attach(_ items: [NSItemProvider]) { log += "<dateien \(items.count)>" }
  func fontSizeChanged(_ points: Double) { log += "<schrift \(points)>" }

  static func shown(_ s: String) -> String {
    s.unicodeScalars.map { $0.value == 0x1B ? "^[" : $0.value < 0x20 ? "^" + String(Unicode.Scalar($0.value + 64)!) : $0.value == 0x7F ? "^?" : String($0) }.joined()
  }
}

@MainActor final class Meter: NSObject {
  private let scroll: UIScrollView, done: (String) -> Void, flood: Bool
  private var link: CADisplayLink?, times: [Double] = [], gaps: [Double] = [], last = 0.0, begun = 0.0, fedAt: Date?, parsed = 0.0, dir = -1.0
  init(_ s: UIScrollView, flood f: Bool, done d: @escaping (String) -> Void) { scroll = s; flood = f; done = d }
  static func scroller(_ v: UIView) -> UIScrollView? {
    if String(describing: Swift.type(of: v)) == "Canvas" { return v as? UIScrollView }
    for s in v.subviews { if let f = scroller(s) { return f } }
    return nil
  }
  func fed(_ d: Date) { fedAt = d }
  func start() {
    let l = CADisplayLink(target: self, selector: #selector(tick)); l.add(to: .main, forMode: .common); link = l
    begun = CACurrentMediaTime()
  }
  @objc private func tick(_ l: CADisplayLink) {
    let now = CACurrentMediaTime()
    if last > 0 { gaps.append(l.timestamp - last) }
    last = l.timestamp
    if !flood {
      // 6000 Punkt in der Sekunde: ein kräftiger Wisch
      var y = scroll.contentOffset.y + dir * 100
      if y < 0 { y = 0; dir = 1 }
      scroll.setContentOffset(CGPoint(x: 0, y: y), animated: false)
      scroll.layoutIfNeeded(); CATransaction.flush()
      times.append(CACurrentMediaTime() - now)
    }
    if now - begun > 5 { finish() }
  }
  private func finish() {
    link?.invalidate(); link = nil
    func ms(_ v: Double) -> String { String(format: "%.2f", v * 1000) }
    let g = gaps.sorted(), t = times.sorted()
    var info = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
    let mb = Int(info.phys_footprint / 1_000_000)
    if g.isEmpty { done("keine Bilder"); return }
    done("Bilder \(g.count) in 5 s, Abstand Mitte \(ms(g[g.count / 2])) längster \(ms(g.last!)) ms" + (t.isEmpty ? "" : ", Hauptfaden je Bild Mitte \(ms(t[t.count / 2])) 99 % \(ms(t[t.count * 99 / 100])) längster \(ms(t.last!)) ms") + ", Speicher \(mb) MB")
  }
}
