import Foundation
import Testing
@testable import Werkbank

/// Der Weg vom Teilen-Ziel in die App. Läuft im Simulator mit dem echten Schlüsselbund.
@Suite(.serialized) struct SealedTests {
  private func file(_ d: Data) throws -> URL { let u = try Intake.place("Plan Übersicht.pdf"); try d.write(to: u); return u }

  @Test(arguments: [0, 1, 999, 1000, 1001, 5000]) func bigFilesComeBackWhole(size: Int) throws {
    let d = Data((0..<size).map { UInt8(truncatingIfNeeded: $0 * 31) }), a = try file(d), b = try Intake.place("zu"), c = try Intake.place("auf")
    try Sealed.seal(a, to: b, chunk: 1000); try Sealed.open(b, to: c)
    #expect(try Data(contentsOf: c) == d); if size > 100 { #expect(try Data(contentsOf: b).range(of: d.prefix(64)) == nil) }
  }
  @Test func cutOrSwappedPiecesAreRefused() throws {
    let a = try file(Data(repeating: 7, count: 3000)), b = try Intake.place("zu"), c = try Intake.place("auf"); try Sealed.seal(a, to: b, chunk: 1000)
    let whole = try Data(contentsOf: b), piece = whole.count / 3
    try whole.prefix(piece * 2).write(to: b); #expect(throws: (any Error).self) { try Sealed.open(b, to: c) }
    try (whole[piece..<2 * piece] + whole[..<piece] + whole[(2 * piece)...]).write(to: b); #expect(throws: (any Error).self) { try Sealed.open(b, to: c) }
    try Data().write(to: b); #expect(throws: (any Error).self) { try Sealed.open(b, to: c) }
    var bent = whole; bent[50] ^= 1; try bent.write(to: b); #expect(throws: (any Error).self) { try Sealed.open(b, to: c) }
  }
  @Test func outboxKeepsNameAndTarget() throws {
    for p in Outbox.list() { Outbox.drop(p) }
    let a = try file(Data("hallo".utf8)); try Outbox.put(a, project: "p1", session: "s1")
    let l = Outbox.list(); #expect(l.map(\.name) == ["Plan Übersicht.pdf"]); #expect(l.first?.project == "p1" && l.first?.session == "s1")
    let raw = try FileManager.default.contentsOfDirectory(at: Outbox.dir, includingPropertiesForKeys: nil).map { try Data(contentsOf: $0) }
    #expect(raw.allSatisfy { $0.range(of: Data("Plan".utf8)) == nil && $0.range(of: Data("hallo".utf8)) == nil })
    let back = try Outbox.open(l[0]); #expect(back.lastPathComponent == "Plan Übersicht.pdf"); #expect(try String(contentsOf: back, encoding: .utf8) == "hallo")
    Outbox.drop(l[0]); #expect(Outbox.list().isEmpty)
  }
  @Test func theKeyStaysTheSame() throws { #expect(try Sealed.open(Sealed.seal(Data("x".utf8))) == Data("x".utf8)) }
}

/// Der Ausweis unterschreibt so, wie der Kern es prüft
struct IdentityTests {
  @Test func signsWithTheKeyItShows() throws {
    let i = DeviceIdentity(), k = try i.publicKey()
    #expect(k.count > 60); #expect(try DeviceIdentity().publicKey() == k)
    let s = try i.sign(data: Data("probe".utf8)); #expect(s.first == 0x30, "DER erwartet"); #expect(try DeviceVault().cacheKey().count == 32)
  }
}
