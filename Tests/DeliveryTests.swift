import AVFoundation
import CoreTransferable
import Foundation
import Testing
import UniformTypeIdentifiers
import WerkbankKern
@testable import Werkbank

/// Was geteilt wurde, kommt an oder wird genannt, und nichts davon hält den Rest auf
@MainActor @Suite(.serialized) struct DeliveryTests {
  private let store: Store, project: String
  init() throws {
    let ear = Ear(), s = Store(demo: false, client: Client.demo(lang: "de", scene: "voll", cacheDir: NSTemporaryDirectory() + UUID().uuidString, watcher: ear), ear: ear)
    Texts.current = Texts(.de); for p in Outbox.list() { Outbox.drop(p) }
    store = s; project = try #require(s.projects.first { s.rights($0.id).work }?.id)
  }
  private func put(_ name: String) throws { let u = try Intake.place(name); try Data(name.utf8).write(to: u); try Outbox.put(u, project: project, session: nil) }

  @Test func aBrokenPieceDoesNotHoldUpTheRest() async throws {
    try put("kaputt.pdf"); let bad = try #require(Outbox.list().first); try Data("zu kurz".utf8).write(to: Outbox.dir.appending(path: bad.id + ".inhalt")); try await Task.sleep(for: .milliseconds(20)); try put("gut.pdf")
    var sent: [String] = [], told: [String] = []; let d = Delivery()
    await d.run(store) { p, _ in told.append(store.notice?.text ?? ""); sent.append(p.name); return "C:\\\(p.name)" }
    #expect(sent == ["gut.pdf"]); #expect(told.first?.contains("„kaputt.pdf“") == true); #expect(Outbox.list().isEmpty)
  }
  @Test func whatNeverArrivesIsDroppedAndTold() async throws {
    try put("nie.pdf"); let d = Delivery(); var tries = 0, now = Date.now
    let no: Delivery.Upload = { _, _ in tries += 1; throw Fail.Failed(phrase: Phrase(key: "remote.errFailed", params: [:])) }
    // Jede Änderung an den Leitungen sieht nach. Verbraucht werden die Versuche trotzdem nicht in Sekunden.
    for _ in 0..<10 { await d.run(store, now: now, upload: no) }; #expect(tries == 1)
    for n in 2...Delivery.most { now += Delivery.pause; await d.run(store, now: now, upload: no); #expect(tries == n); #expect(Outbox.list().isEmpty == (n == Delivery.most)) }
    #expect(store.notice?.text == t("ios.shareFailed", ["name": "nie.pdf"]))
  }
  /// Reißt die Leitung, kostet das keinen Versuch, und mit der nächsten geht es ohne Wartezeit weiter
  @Test func aTornLineCostsNothing() async throws {
    try put("bald.pdf"); let d = Delivery(), now = Date.now
    for _ in 0..<8 { await d.run(store, now: now) { _, _ in throw Fail.Failed(phrase: Phrase(key: "remote.errLost", params: ["name": "PC"])) } }
    #expect(Outbox.list().first?.tries == nil); await d.run(store, now: now) { _, _ in "C:\\bald.pdf" }; #expect(Outbox.list().isEmpty)
  }
  /// Ist das Gerät voll, liegt es nicht an der Datei: Sie bleibt liegen, so oft es auch scheitert
  @Test func troubleOnThisDeviceCostsNoTries() async throws {
    try put("bleibt.pdf"); let d = Delivery(); var now = Date.now
    for _ in 0..<8 { now += Delivery.pause; await d.run(store, now: now) { _, _ in throw CocoaError(.fileWriteOutOfSpace) } }
    #expect(Outbox.list().map(\.name) == ["bleibt.pdf"]); Outbox.list().forEach(Outbox.drop)
  }
  @Test func whatCannotBeReadIsNamedAndTheRestGoesOnce() async throws {
    let good = NSItemProvider(item: Data("hallo".utf8) as NSData, typeIdentifier: UTType.pdf.identifier), bad = NSItemProvider(); good.suggestedName = "gut.pdf"; bad.suggestedName = "Bild.png"
    bad.registerFileRepresentation(forTypeIdentifier: UTType.png.identifier, visibility: .all) { done in done(nil, false, CocoaError(.fileReadCorruptFile)); return nil }
    var h = Handover(); let first = await h.run([bad, good], project: project, session: nil), again = await h.run([bad, good], project: project, session: nil)
    #expect(first == .skipped(["Bild.png"]) && again == first); #expect(Outbox.list().count == 1, "doppelt übergeben"); #expect(h.given == [1]); Outbox.list().forEach(Outbox.drop)
    var none = Handover(); let empty = await none.run([], project: project, session: nil); #expect(empty == .nothing)
  }
  /// Fotos gibt ein Video als Datei heraus. So kommt es auch hier an, ohne je ganz im Speicher zu stehen.
  @Test func aVideoComesAsAFile() async throws {
    let from = try Intake.place("Film.mov"), size = 300 << 20; #expect(FileManager.default.createFile(atPath: from.path, contents: nil)); let f = try FileHandle(forWritingTo: from); try f.truncate(atOffset: UInt64(size)); try f.close()
    let before = Self.memory(), p = try #require(NSItemProvider(contentsOf: from))
    let c = try await withCheckedThrowingContinuation { (k: CheckedContinuation<Clip, any Error>) in _ = p.loadTransferable(type: Clip.self) { k.resume(with: $0) } }
    #expect(try c.url.resourceValues(forKeys: [.fileSizeKey]).fileSize == size && c.url != from); #expect(Self.memory() - before < 100 << 20)
  }
  private static func memory() -> Int {
    var i = task_vm_info_data_t(), n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    _ = withUnsafeMutablePointer(to: &i) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
    return Int(i.phys_footprint)
  }
}

struct BeatTests {
  /// Puffert eine Spur, steht der Takt. War die App angehalten, holt er die Zeit nicht nach.
  @Test func onlyWhatPlayedCounts() {
    var b = Beat(); let t = ContinuousClock.now; b.set(10, now: t)
    b.go(waits: false, now: t + .milliseconds(200)); #expect(abs(b.at - 10.2) < 0.001)
    for k in 2...20 { b.go(waits: true, now: t + .milliseconds(200 * k)) }; #expect(abs(b.at - 10.2) < 0.001, "läuft beim Puffern weiter")
    b.go(waits: false, now: t + .seconds(600)); #expect(abs(b.at - 10.2) < 0.001, "holt nach, was niemand gehört hat")
    b.go(waits: false, now: t + .milliseconds(600_200)); #expect(abs(b.at - 10.4) < 0.001)
  }
}
