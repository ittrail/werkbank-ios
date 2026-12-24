import Foundation
import Testing
import WerkbankKern
@testable import Werkbank

/// Der Kern legt am Ende des Nachsehens immer auf. Ist die App inzwischen vorne, muss sie ihn danach wieder aufnehmen lassen, sonst sitzt man vor einer toten Tafel.
@MainActor struct BackgroundTests {
  private func setup(open: Bool = true) -> (Background, Ears, () -> Void) {
    let ears = Ears(), c = Listening(unsafeFromHandle: Client.demo(lang: "de", scene: "voll", cacheDir: NSTemporaryDirectory() + UUID().uuidString, watcher: Ear()).uniffiCloneHandle())
    c.ears = ears
    let store = Store(demo: false, client: c, ear: Ear()), here = Box(open ? store : nil), s = Settings(UserDefaults(suiteName: "BackgroundTests")!); s.notify = true
    return (Background(s, store: { here.store }, opened: { here.store }), ears, { here.store = store })
  }
  private func until(_ ok: () -> Bool) async -> Bool { for _ in 0..<100 { if ok() { return true }; try? await Task.sleep(for: .milliseconds(20)) }; return ok() }

  @Test func openedInTheMiddleOfAGlance() async {
    let (b, ears, _) = setup()
    let looking = Task { await b.look() }; #expect(await until { ears.all == ["sieht nach"] })
    b.enter(); await looking.value; #expect(await until { ears.all.last == "vorne" && ears.all.contains("legt auf") }, "\(ears.all)")
  }
  @Test func stillAwayNobodyPicksUp() async {
    let (b, ears, _) = setup()
    await b.look(); try? await Task.sleep(for: .milliseconds(100)); #expect(ears.all == ["sieht nach", "legt auf"])
  }
  @Test func inFrontThereIsNothingToGlanceAt() async {
    let (b, ears, _) = setup()
    b.enter(); await b.look(); #expect(await until { !ears.all.isEmpty }); #expect(ears.all == ["vorne"])
  }
  /// Beim Öffnen gab es den Kern noch nicht: Er erfährt es, sobald er da ist
  @Test func theCoreComesLater() async {
    let (b, ears, arrives) = setup(open: false); b.enter(); try? await Task.sleep(for: .milliseconds(50)); #expect(ears.all.isEmpty)
    arrives(); b.resume(); #expect(await until { ears.all == ["vorne"] })
  }
}
@MainActor private final class Box { var store: Store?; init(_ s: Store?) { store = s } }
private final class Ears: @unchecked Sendable {
  private let lock = NSLock(); private var heard: [String] = []
  var all: [String] { lock.withLock { heard } }
  func add(_ s: String) { lock.withLock { heard.append(s) } }
}
/// Ein echter Kern mit Beispieldaten, der mitschreibt, was die App ihm sagt
private final class Listening: Client, @unchecked Sendable {
  var ears: Ears?
  override func foreground(on: Bool) { ears?.add(on ? "vorne" : "weg") }
  override func glance(seconds: UInt32) async -> [Session] { ears?.add("sieht nach"); try? await Task.sleep(for: .milliseconds(300)); ears?.add("legt auf"); return [] }
}
