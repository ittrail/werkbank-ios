import Testing
import UIKit
import WebKit
import WerkbankKern
@testable import Werkbank

/// Eine Seite vom PC darf nichts hinaustragen, ohne dass jemand tippt und dann zustimmt. Geprüft mit dem echten WebKit.
@MainActor @Suite(.serialized) struct OutsideTests {
  private func page(_ o: Outside, _ html: String) async throws -> (WKWebView, SealedWeb.Guard) {
    let g = SealedWeb.Guard("https://seite.example/", o), v = WKWebView(frame: CGRect(x: 0, y: 0, width: 300, height: 300))
    v.navigationDelegate = g; UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.windows.first?.addSubview(v)
    v.loadHTMLString(html, baseURL: URL(string: "https://seite.example/"))
    // Erst weiter, wenn das Skript wirklich geklickt hat
    for _ in 0..<200 { if (try? await v.evaluateJavaScript("window.n") as? Int ?? 0) ?? 0 > 5 { break }; try await Task.sleep(for: .milliseconds(100)) }
    return (v, g)
  }
  private let trap = "<a id=a href='https://example.org/?daten=1'>x</a><script>window.n=0;setInterval(()=>{window.n++;document.getElementById('a').click()},100)</script>"

  @Test func scriptAloneNeverAsks() async throws {
    let o = Outside(); o.assisted = { false }
    let (v, g) = try await page(o, trap); defer { v.removeFromSuperview() }
    // Das Skript hat wirklich geklickt, und die Seite steht noch
    #expect((try await v.evaluateJavaScript("window.n") as? Int ?? 0) > 5); #expect(o.asked == nil); #expect(v.url?.host() == "seite.example"); _ = g
  }
  @Test func oneTapOneQuestion() async throws {
    let o = Outside(); o.assisted = { false }
    let (v, g) = try await page(o, trap); defer { v.removeFromSuperview() }
    o.tap(); try await Task.sleep(for: .milliseconds(500)); #expect(o.asked?.absoluteString == "https://example.org/?daten=1")
    o.answer(false); try await Task.sleep(for: .seconds(1)); #expect(o.asked == nil); _ = g
  }
  @Test func onlyWebAddresses() {
    let o = Outside(); o.assisted = { false }
    for s in ["tel:123", "mailto:a@example.org", "werkbank://koppeln/x", "shortcuts://run", "javascript:1", "file:///etc/hosts", "https://"] { o.tap(); #expect(!o.wants(URL(string: s))); #expect(o.asked == nil) }
    o.tap(); #expect(!o.wants(URL(string: "https://example.org/?d=" + String(repeating: "a", count: 8000))))
    o.tap(); #expect(o.wants(URL(string: "https://bücher.example/a?b=c"))); #expect(o.asked?.absoluteString.contains("xn--bcher-kva") == true)
  }
  @Test func whileAskingNothingQueues() {
    let o = Outside(); o.assisted = { false }
    o.tap(); #expect(o.wants(URL(string: "https://example.org/1"))); o.tap(); #expect(!o.wants(URL(string: "https://example.org/2"))); #expect(o.asked?.path() == "/1")
    o.answer(false); #expect(!o.wants(URL(string: "https://example.org/3")))
  }
  @Test func withVoiceOverItAsksButRarely() {
    let o = Outside(); o.assisted = { true }
    #expect(o.wants(URL(string: "https://example.org/1"))); o.answer(false); #expect(!o.wants(URL(string: "https://example.org/2")))
  }
}

/// Dreht man oder kommt aus dem Kontrollzentrum zurück, steht die Web-App noch so da wie zuvor
@MainActor @Suite(.serialized) struct WebModelTests {
  @Test func turningKeepsThePage() async throws {
    let c = Client.demo(lang: "de", scene: "voll", cacheDir: NSTemporaryDirectory() + UUID().uuidString, watcher: Ear())
    let a = try #require(c.projects().flatMap { c.apps(project: $0.id) }.first { $0.id.hasSuffix("~a1") }), u = try #require(URL(string: try await c.localUrl(project: a.projectId, url: a.url)))
    let web = WebModel.of("p\n" + a.url); #expect(WebModel.of("p\n" + a.url) === web, "nach dem Drehen eine neue Seite")
    UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.windows.first?.addSubview(web.view); defer { web.view.removeFromSuperview() }
    web.open(u); for _ in 0..<100 where web.title.isEmpty { try await Task.sleep(for: .milliseconds(100)) }
    _ = try await web.view.evaluateJavaScript("window.mine = 7"); web.open(u); try await Task.sleep(for: .seconds(1)); #expect(try await web.view.evaluateJavaScript("window.mine") as? Int == 7, "lädt neu")
  }
}
