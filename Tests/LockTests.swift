import Foundation
import Testing
import UIKit
import WerkbankKern
@testable import Werkbank

/// Was hinter der Sperre liegt, lässt sich auch mit Tasten und Links nicht bedienen
@MainActor @Suite(.serialized) struct LockTests {
  private final class Face { var known = false }
  /// Schreibt mit, wann es stumm wird und wann nicht mehr
  private final class Late: UIWindow { var said: [Bool] = []; override var accessibilityElementsHidden: Bool { didSet { said.append(accessibilityElementsHidden) } } }
  private func setUp() -> (AppLock, Store, Face) {
    let ear = Ear(), store = Store(demo: false, client: Client.demo(lang: "de", scene: "voll", cacheDir: NSTemporaryDirectory() + UUID().uuidString, watcher: ear), ear: ear)
    let settings = Settings(UserDefaults(suiteName: UUID().uuidString)!), face = Face(); settings.lock = true; settings.lockAfter = 60
    return (AppLock(settings, possible: { true }, ask: { face.known }), store, face)
  }
  private var keys: UIWindow? { UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first }

  @Test func keysAndLinksWaitForTheFace() async {
    // Die App, in der die Prüfungen laufen, ist nie vorne und hat ihre eigene Abdeckung offen. Es zählt darum, welches Fenster die Tasten hat, nicht auf welcher Stufe es liegt.
    let before = keys
    let (lock, store, face) = setUp(); var hits = 0, links: [Int] = []
    lock.key { hits += 1 }; #expect(hits == 1)
    lock.start(store); #expect(lock.locked); #expect(before != nil && keys !== before && keys?.windowLevel == .alert + 1, "die Tasten gehen noch an das Fenster darunter")
    lock.key { hits += 1 }; lock.whenOpen { links.append(1) }; lock.whenOpen { links.append(2) }; await lock.unlock()
    #expect(lock.locked && hits == 1 && links.isEmpty)
    face.known = true; await lock.unlock(); lock.key { hits += 1 }
    #expect(!lock.locked && hits == 2 && links == [2]); #expect(keys === before, "die Tasten kommen nicht zurück")
  }
  /// Bei langsamem Start entsteht das Fenster der App erst nach dem der Sperre. Vorzulesen ist es trotzdem nicht, und die Tasten bekommt es auch nicht.
  @Test func aLateWindowStaysSilent() async throws {
    let (lock, store, face) = setUp(), scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
    lock.start(store); let late = Late(windowScene: scene); late.rootViewController = UIViewController(); late.makeKeyAndVisible(); defer { late.isHidden = true }
    #expect(late.accessibilityElementsHidden, "hinter der Sperre lesbar"); #expect(!late.isKeyWindow && keys?.windowLevel == .alert + 1, "nimmt der Sperre die Tasten")
    // Die Abdeckung der App, in der die Prüfungen laufen, macht es danach selbst wieder stumm. Darum zählt, was diese Sperre als Erstes tut.
    late.said = []; face.known = true; await lock.unlock(); #expect(late.said.first == false, "bleibt nach dem Entsperren stumm: \(late.said)")
  }
  /// Der Link kommt an, bevor die App weiß, dass sie vorne ist: Ob sie zu ist, entscheidet sich erst dann
  @Test func aLinkDecidesOnlyOnceTheAppIsBack() {
    let (lock, store, _) = setUp(); var n = 0
    lock.leave(store); lock.whenOpen { n += 1 }; #expect(n == 0); lock.enter(store); #expect(n == 1 && !lock.locked)
  }
}

struct SightTests {
  /// Nach einem Fehlschlag geht die Kamera neu auf und sieht denselben Code. Von selbst wählt sie ihn nicht noch einmal.
  @Test func theSameCodeCountsOnce() {
    var s = Sight(); let t = ContinuousClock.now
    // Sekunde, Code, zählt er? Bei 61 ein Wackler, ab 63 ein echtes Wegsehen
    for (at, code, counts) in [(0, nil, false), (0, "a", true), (1, "a", false), (60, "a", false), (61, nil, false), (62, "a", false), (63, nil, false), (65, nil, false), (66, "a", true), (66, "b", true)] as [(Int, String?, Bool)] {
      let got = s.reads(code, now: t + .seconds(at)); #expect(got == counts, "bei \(at)")
    }
  }
}
