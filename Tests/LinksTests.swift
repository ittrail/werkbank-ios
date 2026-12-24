import Testing
import WerkbankKern
@testable import Werkbank

/// Das Zeichen oben rechts folgt dem Desktop: Ein erreichbarer PC genügt für die ganze Leitung
@MainActor struct LinksTests {
  @Test func oneConnectedPCIsEnough() {
    #expect(LinksButton.state([.connected, .connecting, .offline]) == .on); #expect(LinksButton.state([.offline, .connected]) == .on)
    #expect(LinksButton.state([.offline, .connecting]) == .dial)
    #expect(LinksButton.state([.offline, .removed, .versions]) == .off); #expect(LinksButton.state([]) == .off)
  }

  private func away(_ name: String, _ error: String?, locked: Bool = false, status: PeerStatus = .offline, removed: Bool = false) -> Peer {
    Peer(id: name, name: name, color: "", status: status, saidRemoved: removed, since: 0, lastSeen: 1_700_000_000_000, proxy: "https://proxy.example", proxyHost: "proxy.example",
         proxyError: error.map { Phrase(key: $0, params: ["host": "proxy.example"]) }, proxyLocked: locked, granted: nil, version: "", os: .windows, indexing: -1)
  }
  /// Was nicht am Empfang liegt, steht auf der Tafel, und hängen zwei PCs am selben Proxy, nur einmal
  @Test func theBoardSaysWhyTheProxyRefuses() {
    let cert = sentence(Phrase(key: "remote.relayCertificate", params: ["host": "proxy.example"])); #expect(cert.contains("proxy.example"))
    #expect(AwayNote.texts([away("Büro", "remote.relayCertificate"), away("Werkstatt", "remote.relayCertificate")]) == [cert])
    for key in [nil, "remote.relayUnreachable", "remote.relayBusy"] {
      let l = AwayNote.texts([away("Büro", key), away("Werkstatt", key)]); #expect(l.count == 2); #expect(l[0].contains("Büro") && l[1].contains("Werkstatt"))
    }
  }
  /// „Sobald der PC wieder da ist, geht es hier weiter“ verspricht die App nur, wenn es stimmt
  @Test func onlyAnAwayPCComesBackByItself() {
    #expect(AwayNote.reason(away("Büro", nil)) == nil); #expect(AwayNote.reason(away("Büro", "remote.relayUnreachable")) == nil)
    #expect(AwayNote.reason(away("Büro", nil, removed: true))?.contains(t("remote.saidRemoved")) == true); #expect(AwayNote.reason(away("Büro", nil, status: .removed)) == t("remote.statusRemoved", ["name": "Büro"]))
    #expect(AwayNote.reason(away("Büro", nil, status: .versions)) == t("app.awayVersions", ["name": "Büro"])); #expect(AwayNote.reason(away("Büro", "remote.relayCodeNeeded", locked: true)) != nil)
  }
  /// Gilt der eingebaute Zugangscode nicht mehr, hilft auch eine neue Fassung der App. Verlangt der Proxy einen eigenen, steht da, welcher PC ihn braucht.
  @Test func anExpiredBuiltInCodeAsksForAnUpdate() {
    let old = sentence(Phrase(key: "remote.relayCodeExpired", params: ["host": "proxy.example"])); #expect(old.contains("proxy.example"))
    #expect(AwayNote.texts([away("Büro", "remote.relayCodeExpired", locked: true)]) == [old])
    #expect(AwayNote.texts([away("Büro", "remote.relayCodeNeeded", locked: true)]) == [t("app.awayCode", ["name": "Büro"])])
  }
}
