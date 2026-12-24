import SwiftUI
import Testing
import WerkbankKern
@testable import Werkbank

/// Wo ein Verlauf steht, wenn er aufgeht und wenn etwas dazukommt. Gemessen an der fertigen Ansicht in einem Fenster, in den Breiten von Handy und iPad: Vom PC kommt er erst, wenn sie längst gezeichnet ist.
@MainActor @Suite(.serialized) struct EndTests {
  nonisolated static let sizes = [CGSize(width: 375, height: 420), CGSize(width: 393, height: 600), CGSize(width: 490, height: 890), CGSize(width: 820, height: 560), CGSize(width: 1000, height: 1100)]
  private func turns(_ r: Range<Int>, brief: Bool = false) -> [Turn] {
    r.map { i in
      let mine = i % 2 == 0, long = Array(repeating: "Die Tests laufen durch, offen ist nur noch die Liste der Störcodes.", count: 1 + i % 5).joined(separator: " ")
      if brief { return Turn(by: mine ? .you : .claude, text: mine ? "Leg die Datei \(i) an." : "Die Datei `\(i).txt` ist angelegt. " + (i % 3 == 0 ? long : ""), at: Int64(1_700_000_000_000 + i * 60000), tools: mine ? 0 : 1, images: 0) }
      return Turn(by: mine ? .you : .claude, text: mine ? "Leg die Datei \(i) an." : "Datei `\(i).txt` ist angelegt. \(long)\n\n- eins\n- zwei\n\n\(long)", at: Int64(1_700_000_000_000 + i * 60000), tools: mine ? 0 : UInt32(i), images: 0)
    }
  }
  /// Ein PC mit Verlauf, der so lange braucht, wie die Prüfung will
  @MainActor private final class PC { var all: [Turn], wait: Duration, page = 20, earlier = 0; init(_ t: [Turn], _ w: Duration) { all = t; wait = w }
    func fetch(_ before: UInt64?) async -> History { if before != nil { earlier += 1 }; try? await Task.sleep(for: wait); let end = before.map(Int.init) ?? all.count, from = max(0, end - page); return History(turns: Array(all[from..<end]), before: UInt64(from)) }
  }
  @MainActor private final class Open {
    let window: UIWindow, h: HistoryModel, pc: PC
    /// Mit `nav` die ganze App in dieser Größe, sonst nur der Verlauf
    init(_ size: CGSize, _ pc: PC, _ nav: Nav? = nil) throws {
      let ear = Ear(), s = Store(demo: true, client: Client.demo(lang: "de", scene: "voll", cacheDir: NSTemporaryDirectory() + UUID().uuidString, watcher: ear), ear: ear), x = try #require(s.client.sessions().first { $0.id.hasSuffix("~demo-1") })
      self.pc = pc; h = HistoryModel(id: x.id) { await pc.fetch($0) }
      let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
      window = UIWindow(windowScene: scene); window.frame = CGRect(origin: .zero, size: size)
      if let nav {
        let app = AppModel.shared, wide = size.width >= Nav.wideFrom; nav.layout(wide: wide); s.histories[x.id] = h
        window.rootViewController = UIHostingController(rootView: Group { if wide { PadRoot() } else { PhoneRoot() } }.environment(s).environment(nav).environment(app).environment(app.settings).environment(app.network).environment(app.pending))
      } else { window.rootViewController = UIHostingController(rootView: HistoryView(session: x, visible: true, h: h).environment(s).ignoresSafeArea()) }
      window.isHidden = false
    }
    /// Das größte, was sich rollen lässt. Die Projektliste daneben und das Schreibfeld sind kleiner.
    var list: UIScrollView? {
      func all(_ v: UIView) -> [UIScrollView] { ((v as? UIScrollView).map { [$0] } ?? []) + v.subviews.flatMap { all($0) } }
      return all(window).max { $0.bounds.width * $0.bounds.height < $1.bounds.width * $1.bounds.height }
    }
    /// Wie weit es nach unten noch geht. Die Höhe des Inhalts allein taugt dafür nicht, sie ist zum Teil geschätzt und stimmt erst, wenn man dort war. Danach steht der Verlauf am Ende.
    func below() async -> CGFloat {
      guard let l = list else { return .infinity }
      let was = l.contentOffset.y
      for _ in 0..<4 { l.setContentOffset(CGPoint(x: 0, y: max(0, l.contentSize.height + l.adjustedContentInset.bottom - l.bounds.height)), animated: false); try? await Task.sleep(for: .milliseconds(120)) }
      return l.contentOffset.y - was
    }
    func close() { window.isHidden = true; window.rootViewController = nil }
  }
  private func until(_ ok: () -> Bool) async -> Bool { for _ in 0..<100 { if ok() { return true }; try? await Task.sleep(for: .milliseconds(50)) }; return ok() }

  @Test(arguments: sizes, [Duration.zero, .milliseconds(80), .milliseconds(900)]) func itOpensAtTheEnd(_ size: CGSize, _ wait: Duration) async throws {
    let o = try Open(size, PC(turns(0..<60), wait)); defer { o.close() }
    #expect(await until { !o.h.rows.isEmpty }); try await Task.sleep(for: .milliseconds(1200))
    #expect(o.pc.earlier == 0, "holt Früheres, das niemand lesen will"); let b = await o.below(); #expect(b < 30, "\(size) nach \(wait): \(b) unter dem Rand")
  }
  /// Der ganze Weg wie in der App: Die Sitzung geht mit Kopf, Reitern und Schreibfeld auf, und der PC schickt sechs eigene Nachrichten samt Antworten, sobald er so weit ist.
  @Test(arguments: [CGSize(width: 402, height: 874), CGSize(width: 874, height: 402), CGSize(width: 820, height: 1180), CGSize(width: 1180, height: 820)], [0, 60, 200, 700]) func theAppOpensItAtTheEnd(_ size: CGSize, _ wait: Int) async throws {
    let pc = PC(turns(0..<48, brief: true), .milliseconds(wait)); pc.page = 12; let nav = Nav(), o = try Open(size, pc, nav); defer { o.close() }
    try await Task.sleep(for: .milliseconds(400)); nav.open(.session(o.h.id))
    #expect(await until { !o.h.rows.isEmpty }); try await Task.sleep(for: .milliseconds(1500))
    let b = await o.below(); #expect(b < 30, "\(size) nach \(wait) ms: \(b) unter dem Rand")
  }
  /// Beim zweiten und dritten Mal ist die Stelle, die man ansteuert, dieselbe wie zuvor
  @Test(arguments: sizes, 1...3) func whatComesLaterStaysInSight(_ size: CGSize, _ times: Int) async throws {
    let o = try Open(size, PC(turns(0..<30), .milliseconds(300))); defer { o.close() }
    #expect(await until { !o.h.rows.isEmpty }); try await Task.sleep(for: .milliseconds(700))
    for n in 1...times { o.pc.all = turns(0..<30 + n * 2); await o.h.refresh(); try await Task.sleep(for: .milliseconds(700)) }
    let b = await o.below(); #expect(b < 30, "\(size), nach \(times) Nachrichten: \(b) unter dem Rand")
  }
  @Test func whoReadsAboveStaysThere() async throws {
    let o = try Open(Self.sizes[2], PC(turns(0..<40), .milliseconds(50))); defer { o.close() }
    #expect(await until { !o.h.rows.isEmpty }); try await Task.sleep(for: .milliseconds(900)); let l = try #require(o.list)
    // So rollt VoiceOver oder ein Tipp auf die Uhr: ohne Finger
    l.setContentOffset(CGPoint(x: 0, y: l.contentOffset.y - 700), animated: true); try await Task.sleep(for: .milliseconds(900)); let there = l.contentOffset.y
    o.pc.all = turns(0..<44); await o.h.refresh(); try await Task.sleep(for: .milliseconds(900)); #expect(abs(l.contentOffset.y - there) < 30, "springt beim Lesen weg"); let b = await o.below(); #expect(b > 700, "nur \(b) bis zum Ende")
  }
  /// Drehen, ein schmaleres Fenster, die Tastatur
  @Test(arguments: [CGSize(width: 820, height: 560), CGSize(width: 393, height: 600), CGSize(width: 490, height: 330), CGSize(width: 1000, height: 1100)]) func aNewSizeKeepsTheEnd(_ s: CGSize) async throws {
    let o = try Open(Self.sizes[2], PC(turns(0..<40), .milliseconds(300))); defer { o.close() }
    #expect(await until { !o.h.rows.isEmpty }); try await Task.sleep(for: .milliseconds(900))
    o.window.frame.size = s; try await Task.sleep(for: .milliseconds(900)); let b = await o.below(); #expect(b < 30, "\(s): \(b) unter dem Rand")
  }
  /// Passt das zuletzt Geholte ganz auf den Schirm, lädt es Früheres von selbst nach. Auch dann steht unten das Neueste.
  @Test func earlierMessagesGoAbove() async throws {
    let pc = PC(turns(0..<40), .milliseconds(200)); pc.page = 2; let o = try Open(Self.sizes[4], pc); defer { o.close() }
    #expect(await until { o.h.rows.count > 8 }, "lädt nichts nach"); try await Task.sleep(for: .milliseconds(1500)); let b = await o.below(); #expect(b < 30, "\(b) unter dem Rand")
  }
}
